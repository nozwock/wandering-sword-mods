# Graphics Options

AI-Generated.

A [UE4SS] mod that adds more options to **Settings -> Graphics** and persists them to `GameUserSettings.ini`.

## Options Added

- **Quality:** `High`, `Low` (shows `Custom` when values diverge)
- **Resolution Scale:** `50%`, `75%`, `100%`
- **Shadow Quality:** `Low`, `Medium`, `High`, `Epic` _(shadow draw distance is always kept at max)_
- **Anti-Aliasing:** `Off`, `Low`, `Medium`, `High`
- **FPS Limit:** `30`, `60`, `None` _(note: the game's `DefaultEngine.ini` enables `bSmoothFrameRate=True` with an `80` FPS upper bound when `FrameRateLimit` is `0`)_
- And more.

All options apply immediately and save through Unreal's `UGameUserSettings`.

## Manual Low Preset (Without the Mod)

If you want to mimic the Low quality graphics preset the mod provides manually, close the game and replace the `[ScalabilityGroups]` section in:

```text
%LOCALAPPDATA%\Wandering_Sword\Saved\Config\WindowsNoEditor\GameUserSettings.ini
```

with:

```ini
[ScalabilityGroups]
sg.ResolutionQuality=50.000000
sg.ViewDistanceQuality=2
sg.AntiAliasingQuality=0
sg.ShadowQuality=1
sg.PostProcessQuality=1
sg.TextureQuality=1
sg.EffectsQuality=1
sg.FoliageQuality=1
sg.ShadingQuality=1
```

You can also lower `sg.ShadowQuality` (e.g., `0`–`2`) for extra performance, or set `FrameRateLimit=30.0` / `60.0` / `0.0` under `[/Script/Engine.GameUserSettings]` to cap FPS.

To keep shadow draw distance at max when lowering `sg.ShadowQuality`, add this to `Engine.ini` in the same folder:

```ini
[/Script/Engine.RendererSettings]
r.Shadow.DistanceScale=1.0
r.Shadow.RadiusThreshold=0.01
r.LightMaxDrawDistanceScale=1
```

[ue4ss]: https://github.com/UE4SS-RE/RE-UE4SS
