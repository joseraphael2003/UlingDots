# Third-party notices

UlingDots is under the MIT licence (see `LICENSE`), except for the parts below.

## Hyprland and hyprland-plugins (BSD 3-Clause)

- `hypr/patches/`: patches for hyprbars, from https://github.com/hyprwm/hyprland-plugins. `hypr/scripts/build-hyprbars` downloads and builds hyprbars itself.
- `hypr/rules.lua` and `hypr/binds.lua`: a few rules and binds from Hyprland's example config, https://github.com/hyprwm/Hyprland.
- `hypr/plugins/x11-titlebar-drag/`: our own plugin. Its entry points and version check follow the example in Hyprland's plugin documentation, and its checks before a drag follow Hyprland's own.

Copyright (c) 2023, Hypr Development
Copyright (c) 2022-2026, vaxerski
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## HyprGlass (BSD 3-Clause)

Not included. `hypr/scripts/build-hyprglass` downloads it from https://github.com/Hyprnux/hyprglass and builds it on your PC; its licence is in its source folder.

## Quickshell (LGPL 3.0)

- `system/quickshell/no-update-groups.patch`: a change to Quickshell, https://git.outfoxxed.me/quickshell/quickshell, under Quickshell's licence (`system/quickshell/LICENSE` and `LICENSE-GPL`).
- `system/quickshell/PKGBUILD`: based on Arch Linux's package, https://gitlab.archlinux.org/archlinux/packaging/packages/quickshell (0BSD).

## Fonts (SIL Open Font License 1.1)

Each font's folder in `shell/assets/fonts/` has its full licence text.

- Uling Dots: made for this project.
- Space Grotesk: Copyright 2020 The Space Grotesk Project Authors, https://github.com/floriankarsten/space-grotesk
- Space Mono: Copyright 2016 The Space Mono Project Authors, https://github.com/googlefonts/spacemono
- Saira: Copyright 2020 The Saira Project Authors, https://github.com/Omnibus-Type/Saira
- Sometype Mono: Copyright 2018 The Sometype Mono Project Authors, https://github.com/googlefonts/sometype-mono
- Instrument Sans: Copyright 2022 The Instrument Sans Project Authors, https://github.com/Instrument/instrument-sans
- Instrument Serif: Copyright 2022 The Instrument Serif Project Authors, https://github.com/Instrument/instrument-serif
- Spline Sans: Copyright 2021 The Spline Sans Project Authors, https://github.com/SorkinType/SplineSans
- Bricolage Grotesque: Copyright 2022 The Bricolage Grotesque Project Authors, https://github.com/ateliertriay/bricolage
- Overpass Mono: Copyright 2021 The Overpass Project Authors, https://github.com/RedHatOfficial/Overpass
- Chakra Petch: Copyright 2018 The Chakra Petch Project Authors, https://github.com/m4rc1e/Chakra-Petch
- Monaspace Xenon: Copyright (c) 2023 GitHub, https://github.com/githubnext/monaspace

Versions and download addresses are in `shell/assets/fonts/SOURCES.md`.

Icons come from Google's Material Symbols (Apache 2.0). The font is not included; it is installed as a package.

## Logos

- `shell/qs/assets/brand/claude.svg` and `openai.svg`: from Simple Icons (CC0 1.0), https://simpleicons.org
- `shell/qs/assets/brand/antigravity.svg`: the one-colour icon from Google's press page, https://antigravity.google/press, with its margin trimmed. Google publishes no reuse licence with it.

The logos only name the service whose usage is shown. They belong to their owners and are not covered by the MIT licence.

## Services

- Weather: [Weather data by Open-Meteo.com](https://open-meteo.com/), CC BY 4.0. The free service is for non-commercial use.
- City lookup: Open-Meteo's geocoding, based on [GeoNames](https://www.geonames.org/), CC BY 4.0.
- Approximate location: https://ipwho.is, only when you press "Use approximate location".

## Trademarks

Claude is a trademark of Anthropic, OpenAI and Codex of OpenAI, Google, Gemini and Antigravity of Google, NordVPN of Nord Security. UlingDots is not affiliated with or endorsed by them or by the Hyprland project.
