# Shared by the two default builds. Keep the last working output until the new
# app (and, for package.sh, its verified image) is ready on the same volume.
begin_build() {
    output="$PWD/build"
    if [[ -L "$output" || ( -e "$output" && ! -d "$output" ) ]]; then
        echo "Expected a regular directory at $output" >&2
        return 1
    fi
    stage="$(mktemp -d "$PWD/.build.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    mkdir "$stage/output"
}

publish_build() {
    if [[ -d "$output" ]]; then
        mv "$output" "$stage/previous"
    fi
    if ! mv "$stage/output" "$output"; then
        if [[ -d "$stage/previous" ]]; then
            trap - EXIT
            mv "$stage/previous" "$output"
            rm -rf "$stage"
        fi
        return 1
    fi
}
