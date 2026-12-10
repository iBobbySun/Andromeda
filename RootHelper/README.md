# Geranium-RH
##### RH stands for RootHelper

A fork of TrollTools RootHelper that is being used in [Geranium](https://github.com/c22dev/Geranium/).
Credits to sourcelocation.

> **Vendored source.** This directory is tracked directly by the Andromeda
> repository, not as a git submodule. It was imported from
> [iBobbySun/Geranium-RH](https://github.com/iBobbySun/Geranium-RH) at commit
> `079bb5d`, a fork of [c22dev/Geranium-RH](https://github.com/c22dev/Geranium-RH).
> Upstream changes must be merged manually.

## Building instructions
1. Install theos, then run `make` in this directory.
2. Copy `.theos/obj/debug/GeraniumRootHelper` to `../Geranium/GeraniumRootHelper`.
3. On RootHide, re-sign the binary on-device outside the jbroot before use; see
   `../docs/SSH_GUIDE.md`.

Bellow is TrollTools README.
# TrollTools
TrollTools - Revolutionizing iOS 15 customisation

https://www.youtube.com/watch?v=7yDOF0a8Q6A 

### Credits
https://github.com/mhdhejazi/Dynamic/blob/master/LICENSE - Apache-2.0

https://github.com/yahoojapan/SwiftyXMLParser - MIT

https://github.com/opa334/TrollStore/blob/main/LICENSE - MIT

https://github.com/SerenaKit/SantanderWrappers

UICache
Copyright: Copyright (c) 2019 CoolStar,
           Modified work Copyright (c) 2020-2022 Procursus Team <team@procurs.us>
           Modified work Copyright (c) 2022 Lars Fröder <opa334@protonmail.com>
License: BSD-4-Clause
