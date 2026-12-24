# Keep the first recipe safe to run alongside builds. Only the explicit
# sections below it may interrupt work or force fresh downloads.

set shell := ["bash", "-euo", "pipefail", "-c"]

# Remove idle Cargo incremental caches (24h) and transcript backups (3d)
safe:
    @{{ source_directory() }}/clean.sh safe

# Show the sizes and paths the default would remove
preview:
    @{{ source_directory() }}/clean.sh preview

# Override all age limits with `days` (0 = hard clean).
# Idle machines only. Stops Gradle and deletes build output and caches
all days="": (nix days) (build days) caches builder (rust days) (ios days) \
    (transcripts days)

# GC Nix: expire generations older than `days` (default 30), keeping the
# newest `keep` (default 3) in each profile regardless of age
nix days="" keep="":
    @{{ source_directory() }}/clean.sh nix "{{ days }}" "{{ keep }}"

# Delete Cargo/npm/Flutter build output untouched for `days` (default 0)
build days="":
    @{{ source_directory() }}/clean.sh build {{ days }}

# Stop Gradle and delete package-manager, app and build caches
caches:
    @{{ source_directory() }}/clean.sh caches

# GC the Nix store inside OrbStack's linux-builder VM
builder:
    @{{ source_directory() }}/clean.sh builder

# Uninstall non-default Rust toolchains unused for `days` (default 7)
rust days="":
    @{{ source_directory() }}/clean.sh rust {{ days }}

# Delete old iOS sim runtimes, DerivedData, DeviceSupport > `days` (default 30)
ios days="":
    @{{ source_directory() }}/clean.sh ios {{ days }}

# Delete `strip-transcript`'s originals older than `days` (default 3)
transcripts days="":
    @{{ source_directory() }}/clean.sh transcripts {{ days }}

# Strip API request copies from Claude Code transcripts (session ids or paths)
strip-transcript +sessions:
    @{{ source_directory() }}/strip-transcript.py {{ sessions }}
