# zig-kernel-ioctl

Módulo carregável do kernel Linux que cria o dispositivo `/dev/zigcalc`. As quatro operações (soma, subtração, multiplicação e divisão de inteiros de 32 bits com sinal) são implementadas em Zig 0.16.0 e executadas dentro do kernel. O programa cliente `zigcalc`, também em Zig, envia as requisições pela chamada de sistema já existente `ioctl(2)`. Nenhuma syscall nova foi criada.

```
cliente zigcalc ── openat("/dev/zigcalc") ── ioctl(fd, ZIGCALC_*, &req) ── close(fd)
                                     │
                          ─ ─ ─ fronteira user/kernel ─ ─ ─
                                     │
              zigcalc_ioctl() (C) ── copy_from_user ── zigcalc_executar() (Zig)
                                                       └─ zig_soma / zig_sub / zig_mult / zig_div
                                  ── copy_to_user ── retorno 0 ou -errno
```

## Estrutura

| Arquivo | Conteúdo |
|---|---|
| `kernel/zigcalc.zig` | Operações, identificação do comando, validação, overflow e códigos de erro, com testes |
| `kernel/zigcalc_abi.zig` | Estrutura `Request` e números dos comandos, compartilhados com o cliente |
| `kernel/zigcalc_ioctl.h` | `struct zigcalc_req` e comandos `_IOWR` do lado C |
| `kernel/zigcalc_glue.c` | Registro do dispositivo (misc), `unlocked_ioctl`, `copy_from_user`/`copy_to_user` e log |
| `kernel/Kbuild` | Monta `zigcalc.ko` a partir de `zigcalc_glue.o` (gcc) e `zigcalc_zig.o` (Zig) |
| `client/main.zig` | Programa cliente |
| `Makefile` | Compilação do módulo, do cliente e dos testes |
| `tests/test.sh` | Testes obrigatórios com o módulo carregado |
| `tests/vm.sh` | Executa `test.sh` numa VM QEMU com o kernel LTS do Alpine |
| `docs/relatorio.pdf` | Relatório técnico |
| `docs/evidencias/` | Logs de compilação, testes, dmesg e strace |

## Preparar o ambiente (Alpine Linux, como root)

```sh
apk add build-base make kmod strace git linux-lts-dev
uname -r
zig version
```

O pacote de headers precisa corresponder ao kernel em execução (`uname -r` termina em `-lts` para o `linux-lts-dev`). O Zig 0.16.0 é instalado separadamente, a partir de `https://ziglang.org/download/`.

## Compilar

```sh
make modulo
make cliente
```

Ou `make` para os dois. Para compilar contra outro kernel instalado: `make KVER=6.18.65-0-lts`.

Testes das funções Zig fora do kernel:

```sh
make teste-zig
```

## Carregar

```sh
insmod ./zigcalc.ko
lsmod | grep zigcalc
modinfo ./zigcalc.ko
ls -l /dev/zigcalc
dmesg | tail -n 30
```

Se `/dev/zigcalc` não aparecer (sistema sem devtmpfs, mdev ou udev):

```sh
mknod /dev/zigcalc c $(tr ':' ' ' < /sys/class/misc/zigcalc/dev)
chmod 666 /dev/zigcalc
```

## Usar

```
$ ./zigcalc soma 10 20
Resultado: 30
$ ./zigcalc sub 50 15
Resultado: 35
$ ./zigcalc mult 7 8
Resultado: 56
$ ./zigcalc div 100 4
Resultado: 25
$ ./zigcalc div 10 0
Erro: divisão por zero
$ ./zigcalc soma 2147483647 1
Erro: transbordamento aritmético
$ ./zigcalc --comando 99 1 2
Erro: comando desconhecido
$ ./zigcalc --ponteiro-invalido soma 1 2
Erro: endereço inválido
```

As opções `--comando` e `--ponteiro-invalido` existem para testar os erros `-ENOTTY` e `-EFAULT` do módulo.

## Testar

Com o módulo compilado, como root:

```sh
sh tests/test.sh
```

O script carrega o módulo, confere `lsmod` e `/dev/zigcalc`, testa as quatro operações e os erros, roda 200 clientes ao mesmo tempo, registra o strace do cliente, descarrega o módulo e procura falhas no `dmesg`. O log fica em `docs/evidencias/`.

Para rodar tudo numa VM descartável, sem carregar o módulo no kernel da máquina:

```sh
apk add linux-lts qemu-system-x86_64 busybox-static cpio
sh tests/vm.sh
```

## Descarregar

```sh
rmmod zigcalc
dmesg | tail -n 5
```

## Contrato de erros

| Situação | Retorno do ioctl | Mensagem do cliente |
|---|---|---|
| Operação válida | 0 | `Resultado: N` |
| Comando desconhecido | `-ENOTTY` | `Erro: comando desconhecido` |
| Ponteiro de usuário inválido | `-EFAULT` | `Erro: endereço inválido` |
| Divisão por zero | `-EDOM` | `Erro: divisão por zero` |
| Transbordamento | `-ERANGE` | `Erro: transbordamento aritmético` |

## Autores

Jefferson Santana, Lucas de Pinho e João Pedro Ferreira Rocha.
