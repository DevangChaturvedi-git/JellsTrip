#!/bin/sh
# JellsTrip Proxmox host firewall. Admin pages only via Caddy/tailnet; ssh stays (keys only).
INFRA="192.168.1.50,192.168.1.90"
iptables -N JT-IN 2>/dev/null; iptables -F JT-IN; iptables -D INPUT -j JT-IN 2>/dev/null; iptables -I INPUT 1 -j JT-IN
iptables -A JT-IN -i lo -j RETURN
iptables -A JT-IN -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
iptables -A JT-IN ! -i vmbr0 -j RETURN
iptables -A JT-IN -s $INFRA -j RETURN
iptables -A JT-IN -p icmp -j RETURN
iptables -A JT-IN -p udp -s 192.168.1.0/24 -j RETURN
iptables -A JT-IN -p udp -m multiport --dports 67,68,5353,41641 -j RETURN
iptables -A JT-IN -p tcp --dport 22 -j RETURN
iptables -A JT-IN -m limit --limit 6/min -j LOG --log-prefix "JTDROP-HOST " --log-level 6
iptables -A JT-IN -j DROP
ip6tables -N JT-IN6 2>/dev/null; ip6tables -F JT-IN6; ip6tables -D INPUT -j JT-IN6 2>/dev/null; ip6tables -I INPUT 1 -j JT-IN6
ip6tables -A JT-IN6 -i lo -j RETURN
ip6tables -A JT-IN6 -p ipv6-icmp -j RETURN
ip6tables -A JT-IN6 -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
ip6tables -A JT-IN6 ! -i vmbr0 -j RETURN
ip6tables -A JT-IN6 -s fe80::/10 -j RETURN
ip6tables -A JT-IN6 -p udp -m multiport --dports 546,5353,41641 -j RETURN
ip6tables -A JT-IN6 -j DROP
echo "host firewall on"
