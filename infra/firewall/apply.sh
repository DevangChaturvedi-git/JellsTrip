#!/bin/sh
# apply both firewalls; everything is undone automatically in 4 minutes unless /root/fw-keep is created
set -e
iptables-save > /root/fw-before.v4; ip6tables-save > /root/fw-before.v6
pct exec 101 -- sh -c 'iptables-save > /root/fw-before.v4; ip6tables-save > /root/fw-before.v6'
cat > /root/fw-rollback.sh <<'R'
#!/bin/sh
[ -f /root/fw-keep ] && exit 0
iptables-restore < /root/fw-before.v4; ip6tables-restore < /root/fw-before.v6
pct exec 101 -- sh -c 'iptables-restore < /root/fw-before.v4; ip6tables-restore < /root/fw-before.v6'
echo "rolled back $(date)" >> /root/fw-rollback.log
R
chmod +x /root/fw-rollback.sh; rm -f /root/fw-keep
systemd-run --on-active=240 --unit=jt-fw-rollback /root/fw-rollback.sh >/dev/null 2>&1 || (sleep 240; /root/fw-rollback.sh) &
install -m 755 /tmp/fw/host-fw.sh /usr/local/sbin/jt-firewall
pct push 101 /tmp/fw/ct101-fw.sh /usr/local/sbin/jt-firewall --perms 0755
/usr/local/sbin/jt-firewall; pct exec 101 -- /usr/local/sbin/jt-firewall
echo APPLIED
