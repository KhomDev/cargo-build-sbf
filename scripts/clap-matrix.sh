#!/usr/bin/env bash
# Runs one argv matrix through cargo-build-sbf and cargo-test-sbf built at the last
# clap 3 commit (OLD) and at master (NEW). Real cargo is replaced by a logging stub.
set -u

OLD=680fe10
NEW=79f2011fa07c47c0776905aa7624761341b736d6
W=$(mktemp -d)
ROOT=$(pwd)
BASE_PATH=$PATH

git remote add up https://github.com/anza-xyz/cargo-build-sbf.git 2>/dev/null
git fetch -q --depth=50 --no-tags up master || { echo "FETCH FAILED"; exit 1; }
git cat-file -e "$OLD^{commit}" && git cat-file -e "$NEW^{commit}" || { echo "COMMITS MISSING"; exit 1; }

git worktree add -q "$W/old" "$OLD" && git worktree add -q "$W/new" "$NEW" || { echo "WORKTREE FAILED"; exit 1; }
for v in old new; do
  (cd "$W/$v" && cargo build -q -p cargo-build-sbf --bins) || { echo "BUILD FAILED: $v"; exit 1; }
  mkdir -p "$W/$v/bin"
  cp "$W/$v/target/debug/cargo-build-sbf" "$W/$v/target/debug/cargo-test-sbf" "$W/$v/bin/"
  cat > "$W/$v/bin/cargo" <<'STUB'
#!/bin/sh
echo "cargo $*" >> "$FAKE_LOG"
case " $* " in *" metadata "*) cat "$META_JSON" ;; esac
exit 0
STUB
  chmod +x "$W/$v/bin/cargo"
  echo "built $v: $("$W/$v/bin/cargo-build-sbf" --version 2>&1 | head -1)"
done

mkdir -p "$W/p"
printf '[package]\nname = "p"\nversion = "0.1.0"\nedition = "2021"\n' > "$W/p/Cargo.toml"
cat > "$W/meta.json" <<JSON
{"packages":[{"name":"p","version":"0.1.0","id":"p 0.1.0 (path+file://$W/p)","source":null,"dependencies":[],"targets":[{"kind":["cdylib"],"crate_types":["cdylib"],"name":"p","src_path":"$W/p/src/lib.rs","edition":"2021","doc":true,"doctest":true,"test":true}],"features":{},"manifest_path":"$W/p/Cargo.toml","metadata":null,"publish":null,"authors":[],"categories":[],"keywords":[],"readme":null,"repository":null,"homepage":null,"documentation":null,"edition":"2021","links":null,"default_run":null,"rust_version":null}],"workspace_members":["p 0.1.0 (path+file://$W/p)"],"workspace_default_members":["p 0.1.0 (path+file://$W/p)"],"resolve":null,"target_directory":"$W/t","workspace_root":"$W/p","metadata":null,"version":1}
JSON

# run_case TOOL ENV ARGS: TOOL is B/BD (build, cargo form/direct) or T/TD (test)
run_case() {
  local tool=$1 envset=$2 argline=$3 v out rc
  local -a args=()
  eval "args=($argline)"
  for v in old new; do
    export PATH="$W/$v/bin:$BASE_PATH" FAKE_LOG="$W/log-$v.txt" META_JSON="$W/meta.json" RUST_LOG=debug
    unset CARGO
    if [ "$envset" != "-" ]; then export "$envset"; fi
    : > "$FAKE_LOG"
    case $tool in
      B)  cmd=(cargo-build-sbf build-sbf -v "${args[@]}") ;;
      BD) cmd=(cargo-build-sbf -v "${args[@]}") ;;
      T)  cmd=(cargo-test-sbf test-sbf --skip-tools-install --no-rustup-override "${args[@]}") ;;
      TD) cmd=(cargo-test-sbf --skip-tools-install --no-rustup-override "${args[@]}") ;;
    esac
    out=$(cd "$W/p" && timeout 120 "${cmd[@]}" 2>&1); rc=$?
    out=$(printf '%s\n' "$out" | sed -e "s#$W/old#W#g" -e "s#$W/new#W#g" -e 's/[0-9]\{2\}:[0-9]\{2\}:[0-9]\{2\}[^ ]*//g')
    log=$(sed -e "s#$W/old#W#g" -e "s#$W/new#W#g" "$FAKE_LOG")
    printf '%s\n' "rc=$rc" "$out" "--- fake cargo log" "$log" > "$W/res-$v.txt"
    unset "${envset%%=*}" 2>/dev/null
    eval "rc_$v=$rc"
  done
  if cmp -s "$W/res-old.txt" "$W/res-new.txt"; then
    echo "CASE $tool [$envset] $argline :: SAME rc=$rc_old"
  else
    echo "CASE $tool [$envset] $argline :: DIFF old_rc=$rc_old new_rc=$rc_new"
    echo "  old:"; head -c 1500 "$W/res-old.txt" | sed 's/^/    /'; echo
    echo "  new:"; head -c 1500 "$W/res-new.txt" | sed 's/^/    /'; echo
  fi
}

# Cases: TOOL|ENV|ARGS   (ENV "-" means none; ENV like SBF_OUT_PATH= sets the variable)
cat > "$W/cases.txt" <<'CASES'
B|-|--sbf-out-dir /x
B|-|--sbf-out-dir=/x
B|-|--sbf-out-dir
B|-|--sbf-out-dir ''
B|-|--sbf-out-dir /x --sbf-out-dir /y
B|-|--arch v1 --arch v2
B|-|--arch=v0
B|-|--arch
B|-|--arch ''
B|-|--arch V3
B|-|--jobs 0
B|-|--jobs 4
B|-|--jobs 4294967295
B|-|--jobs 4294967296
B|-|--jobs -1
B|-|--jobs abc
B|-|--jobs=2
B|-|-j2
B|-|--jobs 2 --jobs 3
B|-|--jobs
B|-|--features a b
B|-|--features a,b
B|-|--features a --features b
B|-|--features a --verbose
B|-|--features
B|-|--features ''
B|-|--tools-version v1.51 --tools-version v1.52
B|-|--tools-version=v1.51
B|-|--tools-version ''
B|-|--patch-binaries-for-nix
B|-|--patch-binaries-for-nix false
B|-|--patch-binaries-for-nix=yes
B|-|--patch-binaries-for-nix --release
B|-|--patch-binaries-for-nix --patch-binaries-for-nix
B|-|--sbf-stack-size 8192
B|-|--sbf-stack-size -1
B|-|--sbf-stack-size 8192 --sbf-stack-size 1
B|-|--sbf-stack-size=abc
B|-|--manifest-path a --manifest-path b
B|-|--debug --debug
B|-|--dump --dump
B|-|--quiet -q
B|-|--lto --lto
B|-|--optimize-size --optimize-size
B|-|--workspace --all
B|-|--all --workspace
B|-|--no-default-features --no-default-features
B|-|--offline --offline
B|-|--disable-remap-cwd --disable-remap-cwd
B|-|--force-tools-install --skip-tools-install
B|-|--abi-v2 --arch v2
B|-|--abi-v2 --arch v3
B|-|--generate-child-script-on-failure --generate-child-script-on-failure
B|-|--sbf-sdk x --sbf-sdk y
B|-|--
B|-|-- a
B|-|-- a b c
B|-|-- -- x
B|-|-- --release -- -x
B|-|-- --features x
B|-|--features a -- b
B|-|foo
B|-|-- a --jobs 2
B|-|--jobs 2 -- --jobs 3
B|-|--arch v1 -- --arch v2
B|-|--debug -- --debug
B|SBF_OUT_PATH=/env|-
B|SBF_OUT_PATH=|-
B|SBF_OUT_PATH=/env|--sbf-out-dir /flag
B|SBF_OUT_PATH=|--sbf-out-dir /flag
B|SBF_OUT_PATH=/env|-- a
B|SBF_OUT_PATH=/env|--sbf-out-dir=
B|SBF_SDK_PATH=|--sbf-sdk x
B|-|--jobs 2 --
BD|-|--sbf-out-dir /x --arch v1
BD|-|-- a
BD|-|foo
BD|-|--jobs 2 --jobs 3
BD|SBF_OUT_PATH=|--sbf-out-dir /flag
T|-|-p a
T|-|-p a -p b
T|-|-p a b
T|-|-p a -- --nocapture
T|-|-- --nocapture
T|-|-- a
T|-|testname -- --nocapture
T|-|testname --  --nocapture
T|-|testname -- -- --nocapture
T|-|-- -- x
T|-|--nocapture
T|-|testname --nocapture
T|-|testname
T|-|--test x
T|-|--test x --test y
T|-|--test
T|-|--features a b
T|-|--features a --features b
T|-|--features a b -p x
T|-|--jobs 0
T|-|--jobs -1
T|-|--jobs 2 --jobs 3
T|-|--jobs abc
T|-|--arch v1 --arch v2
T|-|--arch v9
T|-|--workspace --all
T|-|--no-run --no-run
T|-|-v -v
T|-|--tools-version v1.51 --tools-version v1.52
T|-|--sbf-out-dir a --sbf-out-dir b
T|-|--manifest-path a --manifest-path b
T|-|--no-default-features --no-default-features
T|-|--offline --offline
T|-|-p p --no-run -- --exact
T|-|-p p -- -- --exact
TD|-|-- --nocapture
TD|-|testname -- --nocapture
CASES

while IFS='|' read -r tool envset argline; do
  [ -z "$tool" ] && continue
  [ "$argline" = "-" ] && argline=""
  run_case "$tool" "$envset" "$argline"
done < "$W/cases.txt"

echo "MATRIX DONE work=$W"
cd "$ROOT" && git worktree remove --force "$W/old" && git worktree remove --force "$W/new"
