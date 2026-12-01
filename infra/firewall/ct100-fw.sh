#!/bin/sh
# JellsTrip CT100 (AdGuard + exit node) firewall: Wi-Fi may only use DNS; admin page only via Caddy or Devang's devices.
iptables -N JT-IN 2>/dev/null; iptables -F JT-IN; iptables -D INPUT -j JT-IN 2>/dev/null; iptables -I INPUT 1 -j JT-IN
iptables -N JT-IN-EXT 2>/dev/null; iptables -F JT-IN-EXT
iptables -A JT-IN -i lo -j RETURN
iptables -A JT-IN -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
iptables -A JT-IN -i eth0 -j JT-IN-EXT
iptables -A JT-IN -j RETURN
iptables -A JT-IN-EXT -s 192.168.1.90,192.168.1.200 -j RETURN
iptables -A JT-IN-EXT -p icmp -j RETURN
iptables -A JT-IN-EXT -p udp -s 192.168.1.0/24 -j RETURN
iptables -A JT-IN-EXT -p udp -m multiport --dports 53,67,68,41641 -j RETURN
iptables -A JT-IN-EXT -p tcp -m multiport --dports 22,53,853 -j RETURN
iptables -A JT-IN-EXT -m limit --limit 6/min -j LOG --log-prefix "JTDROP-DNS " --log-level 6
iptables -A JT-IN-EXT -j DROP
ip6tables -N JT-IN6 2>/dev/null; ip6tables -F JT-IN6; ip6tables -D INPUT -j JT-IN6 2>/dev/null; ip6tables -I INPUT 1 -j JT-IN6
ip6tables -A JT-IN6 -i lo -j RETURN
ip6tables -A JT-IN6 -p ipv6-icmp -j RETURN
ip6tables -A JT-IN6 -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
ip6tables -A JT-IN6 ! -i eth0 -j RETURN
ip6tables -A JT-IN6 -s fe80::/10 -j RETURN
ip6tables -A JT-IN6 -p udp -m multiport --dports 546,41641 -j RETURN
ip6tables -A JT-IN6 -j DROP
echo "ct100 firewall on"
