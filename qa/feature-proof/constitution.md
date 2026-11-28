# Feature-proof constitution

1. A `pass` row has evidence from a process that ran on this checkout. An empty pass is a failure.
2. `pending-mac` and `not-executed` are not passes. A twin that emits one of those ids is rejected.
3. The lock is the git tip, the tree id, and the SHA-256 of the canonical matrix body. The digest is 64 hex digits. A 16-digit screen digest is not a lock.
4. The output directory is new. The working tree is clean. A dirty tree is not this tip.
5. The lane does not capture the screen, the microphone, or Bluetooth, and it does not script a permission prompt.
6. No Cap3 surface is added. This lane does not restore one.
7. Repeating the command on an unchanged tip into a second directory does not change the lock. The pull request records one tip and one tree.
