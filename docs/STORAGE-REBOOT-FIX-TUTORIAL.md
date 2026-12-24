# Storage reboot corruption — step-by-step fix tutorial

This is a hands-on troubleshooting sequence for the recurring ext4 corruption on
`/dev/sda3` (label `STORAGE`, UUID `11a3fc27-1010-4302-a234-b88b77467f8c`),
mounted at `/media/artur/STORAGE`.

Run every command in this guide **on the laptop itself** in a terminal. Type
your password when `sudo` asks (nothing appears while typing). If a command
shows an unexpected error, stop and capture the output before continuing.

> **Back up first.** Run a fresh backup before starting, and keep it current
> until the fix is confirmed. Every boot repair carries a small risk of moving
> files to `lost+found`.

**Golden rules**

- Keep **Phase 1** (the safety net) in place for the whole tutorial and afterwards.
- Do the experiments in order. Change **one variable at a time**.
- Stop at the first experiment that passes **3 clean reboots in a row**.
- A boot that takes 15–20 minutes and auto-repairs counts as a **FAIL**, even if
  the server comes up afterwards.

---

## Before you start: verify a backup exists

Check the backup timer:

```bash
systemctl list-timers home-media-backup.timer --no-pager
```

If backups are not current, run a fresh one first (it briefly stops/restarts
the stacks):

```bash
sudo /home/artur/workspace/home-server/backup.sh
```

---

## Phase 1 — Safety net (do this once, keep it always)

### 1.1 Make boot check the filesystem before mounting

```bash
sudo cp -a /etc/fstab /etc/fstab.bak-$(date +%F-%H%M)
sudo sed -i -E '/^UUID=11a3fc27-1010-4302-a234-b88b77467f8c[[:space:]]/ s/[[:space:]]+0[[:space:]]+0[[:space:]]*$/ 0 2/' /etc/fstab
grep STORAGE /etc/fstab
```

Expected last line of output (last field changed from `0` to `2`):

```text
UUID=11a3fc27-1010-4302-a234-b88b77467f8c  /media/artur/STORAGE  ext4  defaults,nofail,noatime  0  2
```

If it does **not** end in `0 2`, restore the backup and stop:

```bash
sudo cp -a /etc/fstab.bak-* /etc/fstab
```

### 1.2 Stop Docker from starting when storage is not mounted

```bash
sudo mkdir -p /etc/systemd/system/docker.service.d
sudo tee /etc/systemd/system/docker.service.d/10-require-storage.conf >/dev/null <<'EOF'
[Unit]
RequiresMountsFor=/media/artur/STORAGE
EOF
sudo systemctl daemon-reload
systemctl show docker.service -p Requires -p After | tr ' ' '\n' | grep STORAGE
```

Expected: at least one line containing `media-artur-STORAGE.mount`. If nothing
is printed, stop before continuing.

---

## The check block — run after every reboot

Paste this block after each login:

```bash
echo "== KERNEL =="; uname -r

echo "== STORAGE =="
if mountpoint -q /media/artur/STORAGE; then
  findmnt -T /media/artur/STORAGE -o TARGET,SOURCE,FSTYPE,OPTIONS
else
  echo "FAIL: STORAGE NOT MOUNTED"
fi

echo "== EXT4 ERRORS / REPAIRS THIS BOOT =="
journalctl -b --no-pager | grep -iE 'FILE SYSTEM WAS MODIFIED|Free blocks count wrong|Group descriptor.*invalid|ext2fs_check_desc|ext4_check_descriptors|group descriptors corrupted|EXT4-fs.*sda3.*(error|corrupt)|Structure needs cleaning' || echo "NONE - GOOD"

echo "== SERVICES =="
systemctl is-active docker media-artur-STORAGE.mount

echo "== HOMEPAGE =="
curl -s -o /dev/null -m 5 -w 'HTTP %{http_code}\n' http://192.168.178.231/
```

### What a PASS looks like

- `STORAGE` shows `/dev/sda3` mounted at `/media/artur/STORAGE`.
- `EXT4 ERRORS / REPAIRS THIS BOOT` prints **`NONE - GOOD`**.
- `docker` and `media-artur-STORAGE.mount` both say **`active`**.
- Homepage returns **`HTTP 200`**.
- Boot was fast (seconds, not 15–20 minutes).

### What a FAIL looks like

- Any `FILE SYSTEM WAS MODIFIED`, `Free blocks count wrong`, `Group descriptor`,
  `ext4_check_descriptors`, or `group descriptors corrupted` lines.
- Or `FAIL: STORAGE NOT MOUNTED`.
- Or Docker says `inactive`.
- A boot that takes 15–20 minutes is automatic fsck repairing corruption — count
  it as **FAIL** even if the server eventually comes up.

If storage is not mounted, **do not start Docker manually**.

**Pass criterion for every experiment:** 3 consecutive PASS results.

---

## Phase 2 — Experiment 1: disable disk write cache

### 2.1 Apply now

```bash
sync
sudo hdparm -W 0 /dev/sda
sudo hdparm -W /dev/sda
```

Expected last line:

```text
write-caching =  0 (off)
```

### 2.2 Make it persist across reboots

```bash
sudo tee /etc/udev/rules.d/85-sda-write-cache-off.rules >/dev/null <<'EOF'
ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="sda", RUN+="/usr/sbin/hdparm -W 0 /dev/%k"
EOF
sudo udevadm control --reload-rules
```

### 2.3 Test

```bash
sudo reboot
```

After logging back in, run the **check block**, then:

```bash
sudo hdparm -W /dev/sda
```

It must say `write-caching = 0 (off)`. Repeat `sudo reboot` → check block →
`sudo hdparm -W /dev/sda` until you have done it **3 times**.

- **3 PASSes in a row → fixed by this workaround. Keep it and stop here.**
- **Any FAIL → roll back and continue to Phase 3.**

### 2.4 Rollback if it failed

```bash
sync
sudo rm -f /etc/udev/rules.d/85-sda-write-cache-off.rules
sudo udevadm control --reload-rules
sudo hdparm -W 1 /dev/sda
sudo hdparm -W /dev/sda
```

Expected: `write-caching = 1 (on)`.

---

## Phase 3 — Experiment 2: mount with `nodelalloc`

### 3.1 Apply

```bash
sudo sed -i -E '/^UUID=11a3fc27-1010-4302-a234-b88b77467f8c[[:space:]]/ s/defaults,nofail,noatime/defaults,nofail,noatime,nodelalloc/' /etc/fstab
grep STORAGE /etc/fstab
sudo systemctl daemon-reload
```

Expected: options contain `defaults,nofail,noatime,nodelalloc` and the line
ends in `0 2`.

### 3.2 Test

```bash
sudo reboot
```

After login, run the **check block**, then:

```bash
findmnt -T /media/artur/STORAGE -o OPTIONS
```

Expected: `OPTIONS` includes `nodelalloc`. Do **3 reboots in a row** with the
same checks.

- **3 PASSes → keep this and stop.**
- **Any FAIL → roll back and continue.**

### 3.3 Rollback if it failed

```bash
sudo sed -i -E '/^UUID=11a3fc27-1010-4302-a234-b88b77467f8c[[:space:]]/ s/,nodelalloc//' /etc/fstab
grep STORAGE /etc/fstab
sudo systemctl daemon-reload
sudo reboot
```

Expected: `nodelalloc` is gone from the fstab line.

---

## Phase 4 — Experiment 3: SATA link power management

### 4.1 Apply

```bash
echo max_performance | sudo tee /sys/class/scsi_host/host0/link_power_management_policy
cat /sys/class/scsi_host/host0/link_power_management_policy

sudo tee /etc/systemd/system/sata-lpm-max.service >/dev/null <<'EOF'
[Unit]
Description=Set SATA link power management to max_performance
After=local-fs.target
Before=docker.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo max_performance > /sys/class/scsi_host/host0/link_power_management_policy'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable --now sata-lpm-max.service
```

Expected: `cat` prints `max_performance`.

### 4.2 Test

```bash
sudo reboot
```

After login, run the **check block**, then:

```bash
cat /sys/class/scsi_host/host0/link_power_management_policy
```

Expected: `max_performance`. Do **3 reboots in a row**.

- **3 PASSes → keep it and stop.**
- **Any FAIL → roll back and continue.**

### 4.3 Rollback if it failed

```bash
sudo systemctl disable --now sata-lpm-max.service
sudo rm -f /etc/systemd/system/sata-lpm-max.service
sudo systemctl daemon-reload
echo med_power_with_dipm | sudo tee /sys/class/scsi_host/host0/link_power_management_policy
cat /sys/class/scsi_host/host0/link_power_management_policy
```

Expected: `med_power_with_dipm`.

---

## Phase 5 — Experiment 4 (last non-kernel option): `data=journal`

This makes writes slower. Try it only if Phases 2–4 failed.

### 5.1 Apply

```bash
sudo sed -i -E '/^UUID=11a3fc27-1010-4302-a234-b88b77467f8c[[:space:]]/ s/defaults,nofail,noatime/defaults,nofail,noatime,data=journal/' /etc/fstab
grep STORAGE /etc/fstab
sudo systemctl daemon-reload
```

Expected: fstab options contain `defaults,nofail,noatime,data=journal` and the
line ends `0 2`.

### 5.2 Test

```bash
sudo reboot
```

After login, run the **check block**, then:

```bash
findmnt -T /media/artur/STORAGE -o OPTIONS
```

Expected: `OPTIONS` includes `data=journal`. Do **3 reboots in a row**.

- **3 PASSes → keep as a temporary workaround and plan a kernel update.**
- **Any FAIL → roll back and go to Phase 6.**

### 5.3 Rollback if it failed

```bash
sudo sed -i -E '/^UUID=11a3fc27-1010-4302-a234-b88b77467f8c[[:space:]]/ s/,data=journal//' /etc/fstab
grep STORAGE /etc/fstab
sudo systemctl daemon-reload
sudo reboot
```

---

## Phase 6 — If all non-kernel workarounds failed: update within 7.0

The installed kernel is `7.0.0-44-generic`; apt metadata showed `7.0.0-56` is
available.

```bash
sudo apt update
apt list --upgradable 2>/dev/null | grep -i linux
sudo apt install linux-generic-hwe-24.04
```

Check the install finishes without errors, then:

```bash
sudo reboot
```

After login:

```bash
uname -r
```

Expected: `7.0.0-56-generic` (or newer). Then run the **check block** and test
**3 clean reboots** as usual. If all 3 pass, you're fixed. Keep the Phase 1
safety net.

---

## If the kernel updates still corrupt the filesystem

Do this only after the steps above fail.

1. Reboot and hold `Esc` (or `Shift`) during startup.
2. Choose **Advanced options for Ubuntu**.
3. Choose **Ubuntu, with Linux 6.17.0-40-generic**.
4. After login run:

   ```bash
   uname -r
   ```

   It must print `6.17.0-40-generic`.

5. Run the **check block**, then do **3 clean reboots**, always selecting
   `6.17.0-40-generic` from the advanced menu.
6. If that fixes it, the kernel is confirmed as the cause; pin
   `6.17.0-40-generic` as the permanent GRUB default and pause automatic 7.0
   kernel updates.

If even `6.17.0-40` fails, send the output of:

```bash
sudo smartctl -a /dev/sda
```

and stop rebooting the machine — at that point the drive/firmware is the likely
problem despite the clean SMART fields.
