# Notes for agents working in this repository

## Scheduled reviews

- **On or after 2027-01-05: review the Claude Desktop GPU workaround.**
  `modules/home/desktop/claude-desktop.nix` starts the app with
  `--disable-gpu` because the kernel on jwilger-t14 logged amdgpu page faults
  for it on 2026-12-04, two of which ended in a failed GPU reset and a dead
  display (kernel 7.3.0, Mesa 26.1.8, claude-desktop 18.19841.1; write-up in
  `docs/incidents/2026-12-04-jwilger-t14-lockup.md` in 10krco/nixos-config).
  Check whether newer kernel, Mesa or Claude Desktop versions have fixed it:
  compare the running versions with those above, look for amdgpu page faults
  since then with `journalctl -k | grep -i 'amdgpu.*page fault'`, and ask John
  whether to try the app without the flag. If it runs cleanly, remove the
  flag, the `claude-desktop-gpu-off` check in `flake.nix`, and this note. If
  not, move the date a month out.
