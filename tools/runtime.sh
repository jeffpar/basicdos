#
# Sourced (from the repository root) by scripts that run pc.js, to set $runtime to what they should run it with: bun,
# if it's installed, since it runs the emulator faster (as of 2026-12-22, a build that takes mkdos.sh 51 seconds with
# node takes 29 with bun), or else node.
#
runtime=node
command -v bun > /dev/null && runtime=bun
