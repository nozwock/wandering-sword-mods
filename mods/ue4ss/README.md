# [UE4SS] Mods

## Installation

1. Install **[UE4SS] v4.0.0**:
    - If you are upgrading from an older UE4SS release (e.g. v3.x), remove any present old UE4SS files from `<GameFolder>/<GameName>/Binaries/Win64/` first:
        ```
        ue4ss/ (back up any other mods you want to keep)
        Mods/  (back up any other mods you want to keep)
        Changelog.md
        dwmapi.dll
        README.md
        UE4SS-settings.ini
        UE4SS.dll
        ```
    - Download the [UE4SS v4.0.0][ue4ss-4.0.0] release archive.
    - Extract its contents into `<GameFolder>/<GameName>/Binaries/Win64/`.
2. Install the mod into `<GameFolder>/<GameName>/Binaries/Win64/ue4ss/Mods/`:
    - For mods that require building, extract the built `<Mod>.zip` archive (see [Building](#building) below).
    - For other mods, copy the mod folder directly.

Refer to [Basic Installation](https://github.com/UE4SS-RE/RE-UE4SS?tab=readme-ov-file#basic-installation) for further details on UE4SS.

## Building

This section pertains to mods that contain a `luabundle.toml` file in their source directory.

Requires [`just`](https://github.com/casey/just), `luarocks` (Lua 5.4), `luac5.4`, `zip`, and `nozwock/luabundle` in `PATH`.

```sh
just zip mods/ue4ss/<Mod>
```

Outputs `mods/ue4ss/<Mod>/dist/<Mod>.zip`.

[ue4ss]: https://github.com/UE4SS-RE/RE-UE4SS
[ue4ss-4.0.0]: https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip
