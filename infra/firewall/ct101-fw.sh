#!/bin/sh
# JellsTrip CT101 firewall. Wi-Fi gets only the front door (Caddy) and media; tailnet gets everything only for Devang's devices.
OWN="100.126.240.6,100.94.243.46,100.90.232.11,100.88.17.70,100.84.127.61"   # mac, phone, dns, nas(host), aura
INFRA="192.168.1.50,192.168.1.200,192.168.1.90"                               # dns box (also tailnet subnet router), proxmox host, self
ipt() { iptables "$@"; }
# ---- containers (published ports) ----
ipt -N DOCKER-USER 2>/dev/null; ipt -F DOCKER-USER; ipt -N JT-DU 2>/dev/null; ipt -F JT-DU
ipt -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
ipt -A DOCKER-USER -i eth0 -j JT-DU
ipt -A DOCKER-USER -i tailscale0 -j JT-DU
ipt -A DOCKER-USER -j RETURN
ipt -A JT-DU -s $INFRA -j RETURN
ipt -A JT-DU -i tailscale0 -s $OWN -j RETURN
for p in 80 443; do ipt -A JT-DU -p tcp -m conntrack --ctorigdstport $p -j RETURN; done            # Caddy for everyone (it decides per site)
for p in 8096 6881 50300; do ipt -A JT-DU -i eth0 -p tcp -m conntrack --ctorigdstport $p -j RETURN; done   # Jellyfin for TVs, torrent, soulseek
for p in 6881 51820; do ipt -A JT-DU -i eth0 -p udp -m conntrack --ctorigdstport $p -j RETURN; done
ipt -A JT-DU -m limit --limit 6/min -j LOG --log-prefix "JTDROP " --log-level 6
ipt -A JT-DU -j DROP
# ---- this container's own services ----
ipt -N JT-IN 2>/dev/null; ipt -F JT-IN; ipt -D INPUT -j JT-IN 2>/dev/null; ipt -I INPUT 1 -j JT-IN
ipt -A JT-IN -i lo -j RETURN
ipt -A JT-IN -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
ipt -N JT-IN-EXT 2>/dev/null; ipt -F JT-IN-EXT
ipt -A JT-IN -i eth0 -j JT-IN-EXT
ipt -A JT-IN -i tailscale0 -j JT-IN-EXT
ipt -A JT-IN -j RETURN
ipt -A JT-IN-EXT -s $INFRA -j RETURN
ipt -A JT-IN-EXT -i tailscale0 -s $OWN -j RETURN
ipt -A JT-IN-EXT -p icmp -j RETURN
ipt -A JT-IN-EXT -p udp -s 192.168.1.0/24 -j RETURN                                  # lan udp: discovery replies, tailscale direct paths
ipt -A JT-IN-EXT -p udp -m multiport --dports 68,41641 -j RETURN
ipt -A JT-IN-EXT -i eth0 -p tcp -m multiport --dports 22,139,445,8088 -j RETURN          # ssh (keys only), samba (password), AURA web
ipt -A JT-IN-EXT -i tailscale0 -p tcp -m multiport --dports 8444 -j RETURN                # tailscale serve
ipt -A JT-IN-EXT -m limit --limit 6/min -j LOG --log-prefix "JTDROP-IN " --log-level 6
ipt -A JT-IN-EXT -j DROP
# ---- IPv6: nothing new comes in from outside except tailscale, torrent, soulseek ----
ip6tables -N JT-IN6 2>/dev/null; ip6tables -F JT-IN6; ip6tables -D INPUT -j JT-IN6 2>/dev/null; ip6tables -I INPUT 1 -j JT-IN6
ip6tables -A JT-IN6 -i lo -j RETURN
ip6tables -A JT-IN6 -p ipv6-icmp -j RETURN
ip6tables -A JT-IN6 -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
ip6tables -A JT-IN6 ! -i eth0 -j RETURN
ip6tables -A JT-IN6 -s fe80::/10 -j RETURN
ip6tables -A JT-IN6 -p udp -m multiport --dports 546,41641,6881 -j RETURN
ip6tables -A JT-IN6 -p tcp -m multiport --dports 6881,50300 -j RETURN
ip6tables -A JT-IN6 -m limit --limit 6/min -j LOG --log-prefix "JTDROP6 " --log-level 6
ip6tables -A JT-IN6 -j DROP
ip6tables -N DOCKER-USER 2>/dev/null; ip6tables -F DOCKER-USER 2>/dev/null
ip6tables -A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN 2>/dev/null
ip6tables -A DOCKER-USER ! -i eth0 -j RETURN 2>/dev/null
ip6tables -A DOCKER-USER -p tcp -m multiport --dports 6881,50300 -j RETURN 2>/dev/null
ip6tables -A DOCKER-USER -p udp --dport 6881 -j RETURN 2>/dev/null
ip6tables -A DOCKER-USER -j DROP 2>/dev/null
echo "ct101 firewall on"
