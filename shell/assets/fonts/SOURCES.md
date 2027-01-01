# Font sources

Every font here is unmodified from its upstream release and licensed under the
SIL Open Font License 1.1; each family's folder holds its licence text as
`OFL.txt`. Only upright fonts are bundled: the variable file when upstream
publishes one, otherwise Regular (and Bold for Uling Dots).

| Family | Version | Upstream URL | Upstream file | Bundled file | SHA-256 |
|---|---|---|---|---|---|
| Saira | 1.101 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/saira | `Saira[wdth,wght].ttf` | `saira/Saira[wdth,wght].ttf` | `9d050fc5a01c85f74c4257c207d50b55d1e40c37308c642f974a2c5003231dde` |
| Sometype Mono | 1.001 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/sometypemono | `SometypeMono[wght].ttf` | `sometypemono/SometypeMono[wght].ttf` | `4095fd328c988392fb00ab867134e69beff0fc16de66ecdd9e7e232c16f16f25` |
| Instrument Sans | 1.000 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/instrumentsans | `InstrumentSans[wdth,wght].ttf` | `instrumentsans/InstrumentSans[wdth,wght].ttf` | `b24f1812584816958afcf22e22d08e44318c5e51651e25d2438efdde389b33b1` |
| Monaspace Xenon Var | 1.400 | https://github.com/githubnext/monaspace/releases/download/v1.400/monaspace-variable-v1.400.zip | `Variable Fonts/Monaspace Xenon/Monaspace Xenon Var.ttf` | `monaspace-xenon/Monaspace Xenon Var.ttf` | `fad8a8dee5c3f2735baaa84e70a536a2a900fb73a41874ce22d73822910f6e24` |
| Spline Sans | 1.001 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/splinesans | `SplineSans[wght].ttf` | `splinesans/SplineSans[wght].ttf` | `65250939de0ab412d2b2349c9cb85304a5919fc3c5d4e74713a2d8a1f45f2947` |
| Bricolage Grotesque | 1.001 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/bricolagegrotesque | `BricolageGrotesque[opsz,wdth,wght].ttf` | `bricolagegrotesque/BricolageGrotesque[opsz,wdth,wght].ttf` | `413e7357809ddd12fd80a96a8a396de0e401638d4acd3cb3e37532f0472ac682` |
| Overpass Mono | 4.000 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/overpassmono | `OverpassMono[wght].ttf` | `overpassmono/OverpassMono[wght].ttf` | `49f230e10251608f0ae1a2ce46be768d7b9ddcbe5cdca2e9f6b762fcbce1ae4f` |
| Chakra Petch | 1.000 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/chakrapetch | `ChakraPetch-Regular.ttf` | `chakrapetch/ChakraPetch-Regular.ttf` | `98fcd638baa5c81ff0316b7538ce330ee3b23b1302726de3526d5933a8ecf986` |
| Chakra Petch | 1.000 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/chakrapetch | `ChakraPetch-Medium.ttf` | `chakrapetch/ChakraPetch-Medium.ttf` | `d480f4f97405fac3600652e2e14fd0b14339031c0af4da11582994878f04d919` |
| Instrument Serif | 1.000 | https://github.com/google/fonts/tree/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/instrumentserif | `InstrumentSerif-Regular.ttf` | `instrumentserif/InstrumentSerif-Regular.ttf` | `498efd461f6ddfcb7a111bf9a565709d2085d48201d501ead960d93e84ffbb88` |
| Space Grotesk | 2.000 | https://github.com/floriankarsten/space-grotesk | `SpaceGrotesk-Regular.otf` | `space-grotesk/SpaceGrotesk-Regular.otf` | `3697c882a7e56163e17a7ffc7500e037da9ad90a86552e49f2678050ba503167` |
| Space Mono | 1.003 | https://github.com/googlefonts/spacemono | `SpaceMono-Regular.otf` | `space-mono/SpaceMono-Regular.otf` | `66aa11b247184a1da6614f9d92b3f455c86ccd704ccbe1e6490a06b7155341cf` |
| Uling Dots | 1.000 | Made for UlingDots (`uling-dots/build.py`) | `build.py` | `uling-dots/UlingDots-Regular.otf`, `uling-dots/UlingDots-Bold.otf` | `f53922d031e70299bfd7778d3d9b20a1b1095bfb11beb01bc90b83175f80acaf`, `836c5a63863e5a75349e1376512683b96ce71ad7ae1d234211d00b2027209e07` |

The Google Fonts files and their `OFL.txt` files are pinned to commit
`d50d12f162efc7bde4ce60f64b03949c56c9f317`. The Monaspace variable file and its
license are from the v1.400 release. Existing Space Grotesk and Space Mono
entries retain their upstream sources above.

Families reported by `fc-scan` (these exact names are used in
`shell/tokens.json`): `Saira`, `Sometype Mono`, `Instrument Sans`,
`Instrument Serif`, `Monaspace Xenon Var`, `Spline Sans`,
`Bricolage Grotesque`, `Overpass Mono`, `Chakra Petch`.
