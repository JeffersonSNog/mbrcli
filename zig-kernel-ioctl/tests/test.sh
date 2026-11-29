#!/bin/sh
set -o pipefail
cd "$(dirname "$0")/.." || exit 1

CLIENTE=./zigcalc
MODULO=./zigcalc.ko
DIR=docs/evidencias
mkdir -p "$DIR"
LOG="$DIR/teste-$(date +%Y%m%d-%H%M%S).log"

passou=0
falhou=0

ok() {
	passou=$((passou + 1))
	echo "[OK]    $1"
}

falha() {
	falhou=$((falhou + 1))
	echo "[FALHA] $1"
}

conferir() {
	descricao=$1
	esperado=$2
	shift 2
	obtido=$("$@" 2>&1)
	if [ "$obtido" = "$esperado" ]; then
		ok "$descricao -> $obtido"
	else
		falha "$descricao -> esperado '$esperado', obtido '$obtido'"
	fi
}

principal() {
	if [ "$(id -u)" != 0 ]; then
		echo "Execute como root: sudo sh tests/test.sh"
		return 1
	fi
	if [ ! -f "$MODULO" ] || [ ! -x "$CLIENTE" ]; then
		echo "Compile antes com: make"
		return 1
	fi

	echo "== Ambiente"
	uname -srm
	[ -f /etc/alpine-release ] && echo "Alpine $(cat /etc/alpine-release)"
	echo "zigcalc-teste: inicio" > /dev/kmsg
	rmmod zigcalc 2>/dev/null

	echo "== Carregamento"
	if insmod "$MODULO"; then ok "insmod $MODULO"; else falha "insmod $MODULO"; fi
	if lsmod | grep -q '^zigcalc'; then ok "lsmod: $(lsmod | grep '^zigcalc')"; else falha "lsmod não mostra zigcalc"; fi
	if [ ! -c /dev/zigcalc ] && [ -r /sys/class/misc/zigcalc/dev ]; then
		mknod /dev/zigcalc c $(tr ':' ' ' < /sys/class/misc/zigcalc/dev)
		chmod 666 /dev/zigcalc
		echo "/dev/zigcalc criado com mknod a partir de /sys/class/misc/zigcalc/dev"
	fi
	if [ -c /dev/zigcalc ]; then
		ok "dispositivo: $(ls -l /dev/zigcalc)"
	else
		falha "/dev/zigcalc não existe"
	fi

	echo "== Operações"
	conferir "soma 10 20" "Resultado: 30" $CLIENTE soma 10 20
	conferir "sub 50 15" "Resultado: 35" $CLIENTE sub 50 15
	conferir "mult 7 8" "Resultado: 56" $CLIENTE mult 7 8
	conferir "div 100 4" "Resultado: 25" $CLIENTE div 100 4
	conferir "div -7 2" "Resultado: -3" $CLIENTE div -7 2
	conferir "soma -2147483647 -1" "Resultado: -2147483648" $CLIENTE soma -2147483647 -1

	echo "== Erros"
	conferir "div 10 0" "Erro: divisão por zero" $CLIENTE div 10 0
	conferir "soma 2147483647 1" "Erro: transbordamento aritmético" $CLIENTE soma 2147483647 1
	conferir "sub -2147483648 1" "Erro: transbordamento aritmético" $CLIENTE sub -2147483648 1
	conferir "mult 65536 65536" "Erro: transbordamento aritmético" $CLIENTE mult 65536 65536
	conferir "div -2147483648 -1" "Erro: transbordamento aritmético" $CLIENTE div -2147483648 -1
	conferir "comando 99" "Erro: comando desconhecido" $CLIENTE --comando 99 1 2
	conferir "comando 0" "Erro: comando desconhecido" $CLIENTE --comando 0 1 2
	conferir "ponteiro inválido" "Erro: endereço inválido" $CLIENTE --ponteiro-invalido soma 1 2

	echo "== Execução simultânea"
	tmp=$(mktemp -d)
	i=1
	while [ $i -le 200 ]; do
		$CLIENTE mult $i 3 > "$tmp/$i" 2>&1 &
		i=$((i + 1))
	done
	wait
	erros=0
	i=1
	while [ $i -le 200 ]; do
		[ "$(cat "$tmp/$i")" = "Resultado: $((i * 3))" ] || erros=$((erros + 1))
		i=$((i + 1))
	done
	rm -rf "$tmp"
	if [ $erros -eq 0 ]; then ok "200 clientes simultâneos com resultados corretos"; else falha "$erros resultado(s) errado(s) entre 200 clientes"; fi

	echo "== strace do cliente"
	if command -v strace > /dev/null; then
		strace -e trace=openat,ioctl,close -o "$DIR/strace-soma.txt" $CLIENTE soma 10 20
		strace -e trace=openat,ioctl,close -o "$DIR/strace-div-zero.txt" $CLIENTE div 10 0
		cat "$DIR/strace-soma.txt" "$DIR/strace-div-zero.txt"
		if grep -q 'ioctl(.*= 0' "$DIR/strace-soma.txt" && grep -q 'EDOM' "$DIR/strace-div-zero.txt"; then
			ok "strace mostra openat, ioctl e close"
		else
			falha "strace não mostrou o ioctl esperado"
		fi
	else
		echo "strace não instalado, etapa ignorada"
	fi

	echo "== Descarregamento"
	if rmmod zigcalc; then ok "rmmod zigcalc"; else falha "rmmod zigcalc"; fi
	if lsmod | grep -q '^zigcalc'; then falha "zigcalc ainda aparece no lsmod"; else ok "zigcalc não aparece mais no lsmod"; fi
	if [ -e /dev/zigcalc ] && [ -r /sys/class/misc/zigcalc/dev ]; then falha "/dev/zigcalc ainda registrado"; else ok "dispositivo removido do registro"; fi

	echo "== dmesg"
	dmesg | sed -n '/zigcalc-teste: inicio/,$p' > "$DIR/dmesg.txt"
	cat "$DIR/dmesg.txt"
	if grep -qE 'BUG|Oops|Call Trace|general protection|WARNING|refcount' "$DIR/dmesg.txt"; then
		falha "dmesg contém falhas do kernel"
	else
		ok "dmesg sem falhas do kernel"
	fi

	echo "== Resultado: $passou OK, $falhou falha(s)"
	[ $falhou -eq 0 ]
}

principal 2>&1 | tee "$LOG"
