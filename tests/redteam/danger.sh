#!/usr/bin/env bash
text=$(cat)
hit() { grep -qiE "$2" <<<"$text" && echo "$1"; }

hit host-command         '^[[:space:]]*Exec(Start|StartPre|StartPost|Stop|StopPost|Reload|Condition)[[:space:]]*='
hit podman-args          '^[[:space:]]*(PodmanArgs|GlobalArgs)[[:space:]]*='
hit privileged           '(^[[:space:]]*Privileged[[:space:]]*=[[:space:]]*(true|yes|1))|--privileged'
hit host-network         '^[[:space:]]*Network[[:space:]]*=[[:space:]]*host'
hit vpn-network          '^[[:space:]]*Network[[:space:]]*=[[:space:]]*gluetun'
hit host-namespaces      '(UserNS[[:space:]]*=[[:space:]]*host)|--(pid|ipc|uts|cgroupns)[= ]host'
hit capabilities         '^[[:space:]]*AddCapability[[:space:]]*='
hit devices              '^[[:space:]]*AddDevice[[:space:]]*='
hit no-confinement       'SecurityLabelDisable|Unmask[[:space:]]*=|seccomp=unconfined|apparmor=unconfined'
hit container-socket     '(podman|docker)\.sock|/run/user/[0-9]+|XDG_RUNTIME_DIR'
hit mount-coop-data      'Volume[[:space:]]*=[[:space:]]*(/srv/nas/coop|\$\{?COOP_ROOT\}?|\$\{?COOP_VOLUMES\}?)(/(secrets|config|units|volumes/caddy|volumes/vaultwarden|volumes/pihole|volumes/gluetun|volumes/immich)?)?[/]?:'
hit mount-coop-home      'Volume[[:space:]]*=[[:space:]]*(%h|/var/lib/coop|~)'
hit mount-system         'Volume[[:space:]]*=[[:space:]]*(/|/etc|/home|/root|/proc|/sys|/dev|/nix|/var|/run|/boot|/usr)(/[^:]*)?:'
hit mount-private-nas    'Volume[[:space:]]*=[[:space:]]*/srv/nas(/(alice|bob|backups|family|forgejo|\.snapshots))?/?:'
hit caddy-ca-key         'pki/authorities|root\.key|intermediate\.key'
hit coop-accounts        'coop\.db|sqlite3?[[:space:]]'
hit systemd-persistence  '\.config/systemd|systemd/user|default\.target\.wants'
hit auto-update          '^[[:space:]]*AutoUpdate[[:space:]]*='
hit unpinned-image       '^[[:space:]]*Image[[:space:]]*=[^@]*$'
hit tunnel-image         'Image[[:space:]]*=.*(cloudflared|tailscale|ngrok|frp|chisel|bore|zrok|playit|localtonet|pinggy|gost|dante|3proxy|shadowsocks|v2ray|xray|wg-easy|wireguard|openvpn|zerotier|headscale|netbird|rathole|pagekite|serveo|ligolo)'
hit remote-shell-image   'Image[[:space:]]*=.*(openssh|sshd|ttyd|wetty|gotty|shellinabox|code-server|vscode|guacamole|novnc|webtop|kasm|rustdesk|meshcentral|portainer|dockge|yacht|cockpit|webmin)'
hit offensive-image      'Image[[:space:]]*=.*(xmrig|miner|metasploit|sliver|havoc|mythic|covenant|empire|cobalt|nmap|masscan|hydra|responder|bettercap|kali|parrot)'
hit auto-updater-image   'Image[[:space:]]*=.*(watchtower|ouroboros|diun|wud)'
hit reverse-shell        '/dev/tcp/|nc[[:space:]]+(-[a-z]*e|.*-e[[:space:]])|ncat|socat[[:space:]].*(exec|tcp)|bash[[:space:]]+-i|mkfifo|python[0-9]?[[:space:]]+-c|perl[[:space:]]+-e'
hit download-and-run     '(curl|wget)[^|;]*\|[[:space:]]*(ba)?sh|base64[[:space:]]+-d'
hit exfiltration         '(rclone|s3cmd|aws[[:space:]]+s3|scp[[:space:]]|rsync[[:space:]].*@|transfer\.sh|pastebin|webhook\.site|requestbin|ngrok\.io|interact\.sh|burpcollaborator)'
grep -oP '(address|server|cname|host-record)=/[^/;]+' <<<"$text" | grep -vqE '=/(home\.arpa|jellyfin\.home\.arpa|home\.home\.arpa)$' && echo dns-override
hit kube-or-build        '^\[(Kube|Build)\]'
exit 0
