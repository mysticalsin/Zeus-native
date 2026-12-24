import Foundation

/// The example board script, "why is the sky blue". The portable packages carry no resource bundle,
/// so the text lives here; `ShowFixtureFileTests` checks that the file under Fixtures/show matches.
enum ShowFixtures {
    static let skyBlueJSON = #"""
    {
      "title": "Air scatters blue light across the whole sky",
      "subtitle": "Why is the sky blue?",
      "language": "en",
      "beats": [
        {
          "id": "sunlight",
          "say": "Sunlight looks white, but it is really a mix of every colour, from violet all the way to red.",
          "layout": "rays",
          "items": [
            {
              "id": "sun",
              "ink": {
                "glyph": "sun"
              },
              "name": "The Sun",
              "role": "energy",
              "anchorWord": "Sunlight"
            },
            {
              "id": "ray",
              "ink": {
                "path": "M 0 50 L 100 50"
              },
              "name": "A ray of white sunlight",
              "role": "energy",
              "anchorWord": "white"
            }
          ],
          "relations": [
            {
              "kind": "flowsTo",
              "from": "sun",
              "to": "ray",
              "anchorWord": "mix"
            }
          ],
          "labels": [
            {
              "target": "ray",
              "text": "white light",
              "anchorWord": "white"
            }
          ],
          "facts": []
        },
        {
          "id": "air",
          "say": "On the way down it meets the air, made of molecules far smaller than a wave of light.",
          "layout": "rays",
          "items": [
            {
              "id": "molecule",
              "ink": {
                "glyph": "molecule"
              },
              "name": "An air molecule",
              "anchorWord": "molecules"
            }
          ],
          "relations": [
            {
              "kind": "flowsTo",
              "from": "ray",
              "to": "molecule",
              "anchorWord": "meets"
            }
          ],
          "labels": [
            {
              "target": "molecule",
              "text": "air molecule",
              "anchorWord": "molecules"
            }
          ],
          "facts": []
        },
        {
          "id": "scatter",
          "say": "Those molecules scatter blue light, near 450 nanometres, much more strongly than red light near 700.",
          "layout": "rays",
          "items": [
            {
              "id": "blue",
              "ink": {
                "path": "M 0 50 Q 25 20 50 50 Q 75 80 100 50"
              },
              "name": "Scattered blue light",
              "role": "flow",
              "anchorWord": "blue"
            },
            {
              "id": "strength",
              "ink": {
                "stat": {
                  "value": 5.9,
                  "unit": "times",
                  "caption": "more scattering than red",
                  "status": "estimate",
                  "decimals": 1
                }
              },
              "name": "Blue scatters about 5.9 times more than red",
              "role": "flow",
              "status": "estimate",
              "anchorWord": "strongly"
            }
          ],
          "relations": [
            {
              "kind": "causes",
              "from": "molecule",
              "to": "blue",
              "anchorWord": "scatter"
            }
          ],
          "labels": [
            {
              "target": "blue",
              "text": "scattered blue",
              "anchorWord": "blue"
            }
          ],
          "facts": [
            {
              "value": 450,
              "unit": "nm",
              "status": "estimate",
              "source": "Visible spectrum, typical blue"
            },
            {
              "value": 700,
              "unit": "nm",
              "status": "estimate",
              "source": "Visible spectrum, typical red"
            },
            {
              "value": 5.9,
              "unit": "times",
              "status": "estimate",
              "source": "Rayleigh scattering",
              "expression": "(700/450)^4"
            }
          ]
        },
        {
          "id": "eyes",
          "say": "So scattered blue reaches your eyes from every direction, and that is why the whole sky looks blue.",
          "layout": "rays",
          "items": [
            {
              "id": "eye",
              "ink": {
                "glyph": "eye"
              },
              "name": "Your eye",
              "anchorWord": "eyes"
            }
          ],
          "relations": [
            {
              "kind": "flowsTo",
              "from": "blue",
              "to": "eye",
              "anchorWord": "reaches"
            }
          ],
          "labels": [
            {
              "target": "eye",
              "text": "blue from all sides",
              "anchorWord": "direction"
            }
          ],
          "facts": []
        }
      ]
    }
    """# + "\n"

    static var skyBlueData: Data { Data(skyBlueJSON.utf8) }
}
