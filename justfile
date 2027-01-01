set dotenv-load

luabundle := env("LUABUNDLE", "luabundle")
lua_version := "5.4"
tree := ".lua_modules"
ue4ss_mods_dir := env("UE4SS_MODS_DIR", "")

[no-cd]
[script]
_check_mod mod_path:
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    if [ ! -d "$mod_dir" ]; then
        echo "error: mod directory not found: {{ mod_path }}" >&2
        exit 1
    fi
    if [ ! -f "$mod_dir/luabundle.toml" ]; then
        echo "error: missing luabundle.toml in $mod_dir" >&2
        exit 1
    fi

[no-cd]
[script]
_check_rockspec mod_path: (_check_mod mod_path)
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    mapfile -t rockspecs < <(find "$mod_dir" -maxdepth 1 -type f -name '*.rockspec' | sort)
    if [ "${#rockspecs[@]}" -eq 0 ]; then
        echo "error: no .rockspec file found in $mod_dir" >&2
        exit 1
    fi
    if [ "${#rockspecs[@]}" -gt 1 ]; then
        echo "error: multiple .rockspec files found in $mod_dir:" >&2
        printf '  %s\n' "${rockspecs[@]}" >&2
        exit 1
    fi

[script]
_check_ue4ss_mods_dir:
    set -euo pipefail
    if [ -z "{{ ue4ss_mods_dir }}" ]; then
        echo "error: UE4SS_MODS_DIR is not set (add it to .env or pass it in the environment)" >&2
        exit 1
    fi
    if [ ! -d "{{ ue4ss_mods_dir }}" ]; then
        echo "error: UE4SS_MODS_DIR does not exist: {{ ue4ss_mods_dir }}" >&2
        exit 1
    fi

[no-cd]
[script]
_stage mod_dir target_dir:
    set -euo pipefail
    if [ ! -d "{{ mod_dir }}/build" ] || [ -z "$(ls -A "{{ mod_dir }}/build")" ]; then
        echo "error: build output is missing or empty in {{ mod_dir }}/build" >&2
        exit 1
    fi
    mkdir -p "{{ target_dir }}/Scripts"
    if [ -d "{{ mod_dir }}/assets" ]; then
        cp -a "{{ mod_dir }}/assets/." "{{ target_dir }}/"
    fi
    touch "{{ target_dir }}/enabled.txt"
    cp -a "{{ mod_dir }}/build/." "{{ target_dir }}/Scripts/"

# Install Lua dependencies for a mod directory into its local LuaRocks tree
[no-cd]
[script]
deps mod_path: (_check_rockspec mod_path)
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    rockspec="$(find "$mod_dir" -maxdepth 1 -type f -name '*.rockspec' -print -quit)"
    luarocks --lua-version {{ lua_version }} --tree "$mod_dir/{{ tree }}" install --only-deps "$rockspec"

# Clean <mod>/build/ and bundle a mod using its luabundle.toml
[no-cd]
[script]
build mod_path: (_check_mod mod_path)
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    rm -rf "$mod_dir/build"
    {{ luabundle }} --config "$mod_dir/luabundle.toml"

# Package <mod>/build/ and optional <mod>/assets/ into <mod>/dist/<mod>.zip
[no-cd]
[script]
zip mod_path: (build mod_path)
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    mod_name="$(basename "$mod_dir")"
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT

    "{{ just_executable() }}" --justfile "{{ justfile() }}" _stage "$mod_dir" "$staging/$mod_name"

    dist_dir="$mod_dir/dist"
    mkdir -p "$dist_dir"
    rm -f "$dist_dir/$mod_name.zip"

    (cd "$staging" && zip -r "$dist_dir/$mod_name.zip" "$mod_name")

# Build and copy the distributable mod folder into UE4SS_MODS_DIR (set via .env or environment)
[no-cd]
[script]
dev mod_path: _check_ue4ss_mods_dir (build mod_path)
    set -euo pipefail
    mod_dir="$(realpath -m "{{ mod_path }}")"
    mod_name="$(basename "$mod_dir")"
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT

    "{{ just_executable() }}" --justfile "{{ justfile() }}" _stage "$mod_dir" "$staging/$mod_name"

    dest="{{ ue4ss_mods_dir }}/$mod_name"
    rm -rf "$dest"
    cp -a "$staging/$mod_name" "$dest"
    echo "Deployed $mod_name to $dest"
