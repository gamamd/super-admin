#!/usr/bin/env bash
# N1 (cursa reală): INSERT de linie în paralel cu rezerva_stoc. Rulare locală, pe o bază de test cu schema din pasul 2
# + migrarea de reparație (NU în producție). Folosire: PSQL="psql -h /tmp/pgt -p 5544 -q -d t" ./pas-2-reparatie-concurenta.sh
# Așteptat: linia inserată în timpul rezervării e REFUZATĂ (comanda înghețată); comanda nu rămâne „rezervată” cu o linie nerezervată.
set -u
PSQL=${PSQL:?setați PSQL}
WS=aaaaaaaa-0000-0000-0000-0000000000c1
ORD=$(cat /proc/sys/kernel/random/uuid)   # ids noi la fiecare rulare (comenzile inghetate nu se sterg)
P1=$(cat /proc/sys/kernel/random/uuid)
fail=0

$PSQL -v ON_ERROR_STOP=1 <<EOF
insert into workspaces(id,name,slug) values ('$WS','CONC','conc-rep') on conflict do nothing;
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values ('$P1','$WS','C1','c-$P1',10,'ms-$P1','product');
insert into stock_cache(product_id,workspace_id,stock) values ('$P1','$WS',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values ('$ORD','$WS','CONC','x@y.md',10);
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values ('$WS','$ORD','$P1','L1',10,1,10);
EOF

# Sesiunea A: rezervă și ține tranzacția deschisă 3 secunde (comanda blocată FOR UPDATE).
$PSQL -v ON_ERROR_STOP=1 -c "begin; select rezerva_stoc('$ORD'); select pg_sleep(3); commit;" >/tmp/conc_a.out 2>&1 &
PID_A=$!
sleep 1
# Sesiunea B: încearcă să adauge o linie în timpul rezervării (trebuie să aștepte, apoi să fie refuzată).
start=$(date +%s)
$PSQL -c "insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values ('$WS','$ORD','$P1','L2-intrusa',10,1,10);" >/tmp/conc_b.out 2>&1
rc_b=$?
waited=$(( $(date +%s) - start ))
wait $PID_A

lines=$($PSQL -At -c "select count(*) from order_items where order_id='$ORD'")
res=$($PSQL -At -c "select stock_reservation from orders where id='$ORD'")
rez=$($PSQL -At -c "select coalesce(sum(qty),0)::int from order_stock_reservations where order_id='$ORD'")
need=$($PSQL -At -c "select coalesce(sum(qty),0)::int from necesar_stoc_comanda('$ORD')")

[ "$rc_b" -ne 0 ] && echo "OK   N1 inserarea in timpul rezervarii a fost refuzata" || { echo "FAIL N1 inserarea a trecut"; fail=1; }
[ "$waited" -ge 1 ] && echo "OK   N1 inserarea a asteptat rezervarea (${waited}s)" || { echo "FAIL N1 inserarea nu a asteptat (${waited}s)"; fail=1; }
[ "$lines" = "1" ] && echo "OK   N1 comanda are o singura linie" || { echo "FAIL N1 linii=$lines"; fail=1; }
[ "$res" = "rezervat" ] && [ "$rez" = "$need" ] && echo "OK   N1 rezervat=$rez, necesar=$need (coerent)" || { echo "FAIL N1 stare=$res rezervat=$rez necesar=$need"; fail=1; }

# Invers: linia vine PRIMA, rezervarea trebuie s-o aștepte și s-o vadă (necesar = 2).
ORD2=$(cat /proc/sys/kernel/random/uuid)
$PSQL -v ON_ERROR_STOP=1 <<EOF
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values ('$ORD2','$WS','CONC2','x@y.md',10);
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values ('$WS','$ORD2','$P1','L1',10,1,10);
EOF
$PSQL -v ON_ERROR_STOP=1 -c "begin; insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values ('$WS','$ORD2','$P1','L2',10,1,10); select pg_sleep(3); commit;" >/tmp/conc_c.out 2>&1 &
PID_C=$!
sleep 1
$PSQL -At -c "select rezerva_stoc('$ORD2')" >/tmp/conc_d.out 2>&1
wait $PID_C
need2=$($PSQL -At -c "select coalesce(sum(qty),0)::int from necesar_stoc_comanda('$ORD2')")
rez2=$($PSQL -At -c "select coalesce(sum(qty),0)::int from order_stock_reservations where order_id='$ORD2'")
[ "$need2" = "2" ] && [ "$rez2" = "2" ] && echo "OK   N1 (invers) rezervarea a vazut ambele linii: rezervat=$rez2, necesar=$need2" || { echo "FAIL N1 (invers) rezervat=$rez2 necesar=$need2 :: $(cat /tmp/conc_d.out)"; fail=1; }

# Datele raman in baza de test (comenzile rezervate sunt inghetate, deci nu se sterg); folositi o baza de test.
exit $fail
