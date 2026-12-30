#!/usr/bin/env python3
"""Temporarily enable normal motion only in a disposable GitHub-hosted Mac profile."""
import contextlib
import os
import platform
import signal
import subprocess
import sys

DOMAIN = "com.apple.universalaccess"
KEY = "reduceMotion"
MARKER = "ZEUS_CI_REQUIRE_NORMAL_MOTION"


def defaults(*arguments):
    result = subprocess.run(["/usr/bin/defaults", *arguments], capture_output=True, text=True,
                            timeout=5, check=False, env={**os.environ, "LC_ALL": "C"})
    if result.returncode != 0:
        raise RuntimeError("defaults command failed")
    return result.stdout.strip()


def read_preference():
    if defaults("read-type", DOMAIN, KEY) != "Type is boolean":
        raise RuntimeError("reduceMotion is not an existing boolean")
    value = defaults("read", DOMAIN, KEY)
    if value not in {"0", "1"}:
        raise RuntimeError("reduceMotion boolean could not be read")
    return value == "1"


def write_preference(value):
    defaults("write", DOMAIN, KEY, "-bool", "true" if value else "false")
    if read_preference() != value:
        raise RuntimeError("reduceMotion write did not persist")


def run_native(arguments):
    import native
    return native.main(arguments)


def interrupted(_signal, _frame):
    raise KeyboardInterrupt


HARNESS_FLAG = "--harness"
HARNESS_KEY = "ZEUS_HARNESS_REDUCE_MOTION"
FILM_CHECK = "native-OnboardingFilmLifecycleTests"
DISPOSABLE_OPT_IN = "ZEUS_CI_DISPOSABLE_MAC_RUNNER"


def hosted_github_mac():
    if platform.system() != "Darwin" or os.environ.get("GITHUB_ACTIONS") != "true":
        return False
    return (os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
            or os.environ.get(DISPOSABLE_OPT_IN) == "1")


def _restore_preference(original):
    try:
        write_preference(original)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        raise ValueError("CI motion profile restoration failed") from error


@contextlib.contextmanager
def hosted_normal_motion(check_id):
    """Normal motion for the decorative-film suite on one disposable hosted Mac.

    The app job already holds this profile for every native suite. Entering again
    would restore the image default while that outer profile is still running, so
    an active marker is left untouched. Other suites, local machines, and
    self-hosted runners never read or write the preference.
    """
    if check_id != FILM_CHECK or os.environ.get(MARKER) == "1" or not hosted_github_mac():
        yield False
        return
    try:
        original = read_preference()
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        raise ValueError("CI motion profile unavailable: existing boolean preference could not be read") from error
    previous = os.environ.get(MARKER)
    try:
        write_preference(False)
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        _restore_preference(original)
        raise ValueError("CI motion profile unavailable") from error
    os.environ[MARKER] = "1"
    try:
        yield True
    finally:
        if previous is None:
            os.environ.pop(MARKER, None)
        else:
            os.environ[MARKER] = previous
        restored = False
        restore_error = None
        try:
            write_preference(original)
            restored = True
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            restore_error = error
        print(f"CI motion profile: film_suite original_reduce_motion={str(original).lower()}; restored={str(restored).lower()}",
              flush=True)
        if restore_error is not None:
            raise ValueError("CI motion profile restoration failed") from restore_error


def run_harness(arguments):
    """Run native checks with reduced motion injected, never touching user defaults."""
    previous = os.environ.get(HARNESS_KEY)
    code = 1
    try:
        os.environ[HARNESS_KEY] = "1"
        code = run_native(arguments)
        if type(code) is not int or not 0 <= code <= 255:
            code = 1
    except KeyboardInterrupt:
        code = 130
    except SystemExit as error:
        code = error.code if type(error.code) is int and 1 <= error.code <= 255 else 1
    except Exception:
        print("CI motion harness failed")
        code = 1
    finally:
        if previous is None:
            os.environ.pop(HARNESS_KEY, None)
        else:
            os.environ[HARNESS_KEY] = previous
    print(f"CI motion harness: wrapper_exit={code}; reduced_motion=injected")
    return code


def main(arguments=None):
    forwarded = list(sys.argv[1:] if arguments is None else arguments)
    if HARNESS_FLAG in forwarded:
        return run_harness([item for item in forwarded if item != HARNESS_FLAG])
    if not hosted_github_mac():
        print("CI motion profile unavailable: requires a GitHub-hosted Mac runner")
        return 1
    try:
        original = read_preference()
    except (OSError, RuntimeError, subprocess.SubprocessError):
        print("CI motion profile unavailable: existing boolean preference could not be read")
        return 1
    previous_marker = os.environ.get(MARKER)
    previous_term = signal.signal(signal.SIGTERM, interrupted)
    code = 1
    restored = False
    try:
        write_preference(False)
        os.environ[MARKER] = "1"
        code = run_native(forwarded)
        if type(code) is not int or not 0 <= code <= 255:
            code = 1
    except KeyboardInterrupt:
        code = 130
    except SystemExit as error:
        code = error.code if type(error.code) is int and 1 <= error.code <= 255 else 1
    except Exception:
        print("CI motion profile or native checks failed")
        code = 1
    finally:
        if previous_marker is None:
            os.environ.pop(MARKER, None)
        else:
            os.environ[MARKER] = previous_marker
        try:
            write_preference(original)
            restored = True
        except (OSError, RuntimeError, subprocess.SubprocessError):
            print("CI motion profile restoration failed")
            code = code or 1
        finally:
            signal.signal(signal.SIGTERM, previous_term)
    print(f"CI motion profile: wrapper_exit={code}; original_reduce_motion={str(original).lower()}; restored={str(restored).lower()}")
    return code


if __name__ == "__main__":
    raise SystemExit(main())
