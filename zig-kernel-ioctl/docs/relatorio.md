# Relatório técnico: zig-kernel-ioctl

**Disciplina:** Sistemas Operacionais
**Autores:** Jefferson Santana, Lucas de Pinho e João Pedro Ferreira Rocha
**Ambiente:** Alpine Linux 3.24.4, kernel 6.18.65-0-lts, Zig 0.16.0, GCC do Alpine, strace 6.19

## 1. Introdução

O objetivo é estender o kernel Linux com uma calculadora de inteiros de 32 bits com sinal, executada em espaço de kernel e escrita em Zig 0.16.0, sem criar uma chamada de sistema nova. A funcionalidade é exposta por um dispositivo de caractere, `/dev/zigcalc`, e acessada pelo programa `zigcalc` através da syscall já existente `ioctl(2)`.

A arquitetura tem três camadas:

1. **Cliente (user space, Zig):** interpreta os argumentos, abre `/dev/zigcalc`, preenche uma `Request { a, b, resultado }` e chama `ioctl(fd, cmd, &req)`. Ele não faz nenhum cálculo.
2. **Glue do módulo (kernel, C):** registra o dispositivo, recebe o `ioctl` em `zigcalc_ioctl()`, valida o comando, copia a estrutura do usuário com `copy_from_user()`, chama o Zig e devolve o resultado com `copy_to_user()`.
3. **Lógica do módulo (kernel, Zig):** `zigcalc_executar()` identifica a operação e chama `zig_soma`, `zig_sub`, `zig_mult` ou `zig_div`, que fazem a conta com verificação de transbordamento e devolvem `0` ou um código `-errno`.

## 2. Fundamentação técnica

**Módulos carregáveis.** Um LKM é um arquivo ELF relocável (`.ko`) que o kernel liga a si mesmo em tempo de execução. `insmod` lê o arquivo e chama a syscall `init_module`/`finit_module`. O kernel resolve os símbolos não definidos do módulo contra os símbolos exportados (`EXPORT_SYMBOL`), aplica as relocações, executa a função registrada com `module_init` e, no `rmmod`, a registrada com `module_exit`. O campo `vermagic` (no nosso caso `6.18.65-0-lts SMP preempt mod_unload modversions`) garante que o módulo foi compilado para aquele kernel.

**Dispositivos de caractere.** Um arquivo em `/dev` com tipo `c` guarda um par major/minor. Ao ser aberto, o kernel usa esse par para encontrar o driver. Usamos a infraestrutura *misc* (major 10), que distribui minors dinamicamente e cria o nó do dispositivo. Na execução, o módulo recebeu major 10 e minor 259.

**Chamadas de sistema.** Um processo em modo usuário (anel 3) não pode chamar funções do kernel. Ele coloca o número da syscall e os argumentos em registradores e executa a instrução `syscall`, que troca o processador para o anel 0 e salta para o ponto de entrada configurado pelo kernel.

**Comunicação entre espaços.** O kernel nunca usa diretamente um ponteiro vindo do usuário: copia os dados com `copy_from_user()` e `copy_to_user()`, que verificam o endereço e tratam falhas de página sem derrubar o sistema.

## 3. Implementação

### 3.1 Funções em Zig (`kernel/zigcalc.zig`)

| Função | O que faz |
|---|---|
| `soma`, `sub`, `mult` | Usam `@addWithOverflow`, `@subWithOverflow` e `@mulWithOverflow`. O segundo elemento da tupla indica transbordamento, que vira `error.Transbordamento`. |
| `div` | Rejeita `b == 0` (`error.DivisaoPorZero`) e o único caso que transborda na divisão de `i32`: `-2147483648 / -1`. Usa `@divTrunc`, como a divisão inteira de C. |
| `zig_soma`, `zig_sub`, `zig_mult`, `zig_div` | Exportadas com `export fn` (ABI C). Gravam o resultado no ponteiro de saída e devolvem `0`, `-EDOM`, `-ERANGE` ou `-EINVAL` (ponteiro nulo). |
| `zigcalc_executar(nr, req)` | Identifica a operação pelo número do comando (1 a 4) e devolve `-ENOTTY` para números desconhecidos. |

Os tipos compartilhados estão em `kernel/zigcalc_abi.zig`: `Request` é um `extern struct` com três `i32`. Um bloco `comptime` falha a compilação se o tamanho não for 12 bytes ou se os offsets não forem 0, 4 e 8, os mesmos de `struct zigcalc_req` em `zigcalc_ioctl.h`. O cliente importa o mesmo arquivo, então os dois lados não podem divergir.

Os testes (`make teste-zig`) rodam as funções fora do kernel: 6 testes, todos passando (`docs/evidencias/zig-test.log`).

### 3.2 Glue em C (`kernel/zigcalc_glue.c`)

- `misc_register()` com `MISC_DYNAMIC_MINOR`, nome `zigcalc` e `mode = 0666`.
- `struct file_operations` com `.unlocked_ioctl = zigcalc_ioctl` e `.compat_ioctl = compat_ptr_ioctl`.
- `zigcalc_ioctl()` confere `_IOC_TYPE(cmd) == 'z'`, `_IOC_DIR(cmd) == _IOC_READ | _IOC_WRITE` e `_IOC_SIZE(cmd) == sizeof(struct zigcalc_req)`. Qualquer outro comando recebe `-ENOTTY`. O número da operação (`_IOC_NR`) é repassado ao Zig, que decide se ele existe.
- `copy_from_user()` falhando devolve `-EFAULT`. O resultado volta com `copy_to_user()`.
- A estrutura é uma variável local (pilha), então cada chamada tem a sua cópia. O único estado global é um contador `atomic64_t` de requisições, exibido no descarregamento.
- O log usa `pr_info_ratelimited`, para que muitos clientes simultâneos não inundem o `dmesg`.

### 3.3 Comandos ioctl

| Comando | Definição | Valor |
|---|---|---|
| `ZIGCALC_SOMA` | `_IOWR('z', 1, struct zigcalc_req)` | `0xC00C7A01` |
| `ZIGCALC_SUB` | `_IOWR('z', 2, struct zigcalc_req)` | `0xC00C7A02` |
| `ZIGCALC_MULT` | `_IOWR('z', 3, struct zigcalc_req)` | `0xC00C7A03` |
| `ZIGCALC_DIV` | `_IOWR('z', 4, struct zigcalc_req)` | `0xC00C7A04` |

`_IOWR` codifica direção (leitura e escrita, bits 30 e 31), tamanho do argumento (12, bits 16 a 29), tipo (`'z'` = `0x7A`) e número da operação. O strace decodifica exatamente esses campos: `_IOC(_IOC_READ|_IOC_WRITE, 0x7a, 0x1, 0xc)`. No cliente, o mesmo valor é gerado por `std.os.linux.IOCTL.IOWR(abi.magic, nr, Request)`.

### 3.4 Integração com o Kbuild

```make
obj-m := zigcalc.o
zigcalc-y := zigcalc_glue.o zigcalc_zig.o

quiet_cmd_zig = ZIG     $@
      cmd_zig = $(ZIG) build-obj $(ZIG_KERNEL_FLAGS) -femit-bin=$@ $<

$(obj)/zigcalc_zig.o: $(src)/zigcalc.zig $(src)/zigcalc_abi.zig FORCE
	$(call if_changed,zig)

targets += zigcalc_zig.o
```

`obj-m` declara o módulo `zigcalc.ko`, e `zigcalc-y` lista seus objetos. O `zigcalc_glue.o` é compilado pelo GCC com as regras normais do Kbuild. Para o `zigcalc_zig.o`, que não tem fonte `.c`, criamos uma regra própria que chama `zig build-obj`. O `if_changed` grava o comando num arquivo `.cmd`, o que faz o objeto ser recompilado se as flags mudarem, e o `targets +=` registra o arquivo para o Kbuild. Depois disso, o Kbuild liga os dois objetos em `zigcalc.o` (`ld -r`), roda o `objtool` e o `modpost` e gera o `zigcalc.ko`.

A saída da compilação mostra as duas origens (`docs/evidencias/build.log`):

```
  CC [M]  zigcalc_glue.o
  ZIG     zigcalc_zig.o
  LD [M]  zigcalc.o
  ...
  LD [M]  zigcalc.ko
```

E os símbolos Zig estão dentro do `.ko` (`docs/evidencias/simbolos.txt`):

```
0000000000000203 T zig_div
0000000000000243 T zig_mult
00000000000001d5 T zig_soma
0000000000000272 T zig_sub
0000000000000164 T zigcalc_executar
```

### 3.5 Flags do compilador Zig para o kernel

| Flag | Motivo |
|---|---|
| `-target x86_64-freestanding-none` | Sem sistema operacional nem libc. O código não pode depender de nada do espaço de usuário. |
| `-mcmodel=kernel` | O kernel x86-64 e seus módulos ficam nos últimos 2 GB do espaço de endereços. Esse modelo gera relocações `R_X86_64_32S`, que encontramos no objeto. |
| `-mno-red-zone` | No kernel, uma interrupção pode usar a pilha atual a qualquer momento e sobrescreveria a "red zone" de 128 bytes abaixo de `rsp`. |
| `-mcpu=...-mmx-sse-sse2+soft_float` | O kernel não salva os registradores de FPU/SIMD ao entrar em modo kernel. O código não pode usá-los. |
| `+retpoline_indirect_branches`, `+retpoline_indirect_calls`, `+retpoline_external_thunk` | Impedem o LLVM de gerar tabelas de saltos (ver seção 6). |
| `-fno-PIC` | O código do kernel não é independente de posição. |
| `-fno-stack-protector`, `-fno-stack-check` | O protetor de pilha do Zig usaria símbolos e mecanismos diferentes dos do kernel. |
| `-fno-unwind-tables` | Evita a seção `.eh_frame`, que o kernel não usa. |
| `-fno-builtin` | Evita chamadas implícitas a `memcpy`/`memset`. |
| `-O ReleaseSmall` | Desliga as verificações de segurança do Zig, que chamariam o tratador de pânico da biblioteca padrão. Os erros são tratados explicitamente. |

Os símbolos indefinidos do `.ko` (`nm -u`) são todos do kernel e vêm do código C (`_copy_from_user`, `misc_register`, `_printk`...). O objeto Zig não depende de nenhum símbolo externo.

### 3.6 Cliente (`client/main.zig`)

O cliente usa `std.os.linux.openat`, `std.os.linux.ioctl` e `std.os.linux.close`, que correspondem diretamente às syscalls vistas no strace. O retorno do `ioctl` é traduzido com `std.os.linux.errno()`: `.DOM`, `.RANGE`, `.NOTTY` e `.FAULT` viram as mensagens de erro. Os operandos são lidos com `std.fmt.parseInt(i32, ...)`, então um número fora de 32 bits é rejeitado antes de chegar ao kernel.

### 3.7 Criação do dispositivo

`misc_register()` chama `device_create_with_groups()` (`drivers/char/misc.c`). Com `CONFIG_DEVTMPFS=y` no kernel do Alpine, o nó `/dev/zigcalc` aparece sozinho no devtmpfs, com major 10 e o minor sorteado (259). Num sistema sem devtmpfs, o mdev ou o udev do Alpine criam o nó a partir do evento do kernel, e o par major:minor também fica em `/sys/class/misc/zigcalc/dev`. O `test.sh` usa esse arquivo para criar o nó com `mknod` quando ele não existe.

## 4. Testes e resultados

Os testes foram executados numa VM QEMU com KVM, bootando o kernel `vmlinuz-lts` 6.18.65-0-lts do Alpine 3.24.4 com um initramfs mínimo (busybox e strace do Alpine, `zigcalc.ko`, cliente e scripts). O script `tests/vm.sh` reproduz o procedimento, e o `tests/test.sh` também pode ser rodado diretamente numa VM Alpine.

| Teste | Resultado obtido |
|---|---|
| Carregamento do módulo | `insmod ./zigcalc.ko` sem erro |
| Consulta com lsmod | `zigcalc 12288 0` |
| `/dev/zigcalc` | `crw-rw-rw- 10, 259` |
| Soma | `soma 10 20` → `Resultado: 30` |
| Subtração | `sub 50 15` → `Resultado: 35` |
| Multiplicação | `mult 7 8` → `Resultado: 56` |
| Divisão | `div 100 4` → `Resultado: 25`; `div -7 2` → `Resultado: -3` |
| Limite de 32 bits | `soma -2147483647 -1` → `Resultado: -2147483648` |
| Divisão por zero | `Erro: divisão por zero` (`-EDOM`) |
| Transbordamento | soma, sub, mult e `div -2147483648 -1` → `Erro: transbordamento aritmético` (`-ERANGE`) |
| Comando desconhecido | `--comando 99` e `--comando 0` → `Erro: comando desconhecido` (`-ENOTTY`) |
| Ponteiro inválido | `--ponteiro-invalido` → `Erro: endereço inválido` (`-EFAULT`) |
| Execução simultânea | 200 clientes em paralelo, todos com o resultado correto |
| Descarregamento | `rmmod zigcalc` sem erro, módulo some do `lsmod` e o dispositivo deixa de existir |
| dmesg | Sem `BUG`, `Oops`, `WARNING` ou `Call Trace` |

**Total: 23 verificações OK, 0 falhas** (`docs/evidencias/teste-20261125-143222.log`).

Trecho do `dmesg` (`docs/evidencias/dmesg.txt`):

```
zigcalc: loading out-of-tree module taints kernel.
zigcalc: module verification failed: signature and/or required key missing - tainting kernel
zigcalc: carregado, /dev/zigcalc com major 10 e minor 259
zigcalc: pid 530 op 1 a=10 b=20 resultado=30
zigcalc: pid 536 op 4 a=10 b=0 erro -33
zigcalc: pid 537 op 1 a=2147483647 b=1 erro -34
zigcalc: pid 541 op 99 a=1 b=2 erro -25
zigcalc: pid 543 ponteiro inválido 0000000000000000
zigcalc: descarregado após 215 requisições
```

As duas primeiras linhas são esperadas: o módulo é externo à árvore do kernel e não está assinado. O kernel do Alpine tem `CONFIG_MODULE_SIG=y`, mas não `CONFIG_MODULE_SIG_FORCE`, então aceita o módulo e marca o kernel como "tainted". As 215 requisições são as 15 do bloco de testes, mais os 200 clientes simultâneos.

### 4.1 Investigação com strace

```
openat(AT_FDCWD, "/dev/zigcalc", O_RDWR|O_CLOEXEC) = 3
ioctl(3, _IOC(_IOC_READ|_IOC_WRITE, 0x7a, 0x1, 0xc), 0x7ffea0c0b494) = 0
close(3)                                = 0
+++ exited with 0 +++
```

- **Abertura:** `openat` devolve o descritor 3 (0, 1 e 2 são a entrada, a saída e os erros padrão).
- **Chamada:** `ioctl` recebe o descritor 3, o comando `0xC00C7A01` (leitura e escrita, tipo `0x7a` = `'z'`, número 1 = soma, tamanho 12 bytes) e o endereço da `Request` na pilha do cliente.
- **Retorno:** `0` indica sucesso, e o resultado volta escrito na própria estrutura.
- **Fechamento:** `close(3)`.

Na divisão por zero, o retorno é `-1 EDOM (Domain error)`: o kernel devolveu `-33`, e a biblioteca de syscalls transforma isso em `-1` mais o código de erro, que o strace mostra pelo nome.

**Por que aparece `ioctl` e não `zig_soma`?** O strace usa `ptrace` para parar o processo na entrada e na saída de cada chamada de sistema, ou seja, só enxerga a fronteira entre usuário e kernel. `zig_soma` não é uma syscall: é uma função comum dentro do kernel, chamada por outra função do kernel. O caminho é: `syscall` → `entry_SYSCALL_64` → `do_syscall_64()` → `__x64_sys_ioctl` (`SYSCALL_DEFINE3(ioctl)` em `fs/ioctl.c`) → `do_vfs_ioctl()` → `vfs_ioctl()` → `filp->f_op->unlocked_ioctl`, que é `zigcalc_ioctl()` → `zigcalc_executar()` → `zig_soma()`. Tudo isso acontece entre a entrada e a saída da mesma syscall `ioctl`.

## 5. Investigação do kernel

### 5.1 Arquivos e funções examinados (Linux 6.18)

| Arquivo | Função ou estrutura | Responsabilidade |
|---|---|---|
| `include/linux/fs.h` | `struct file_operations`, campo `unlocked_ioctl` (`long (*)(struct file *, unsigned int, unsigned long)`) | Tabela de operações de um arquivo aberto. O driver preenche os ponteiros que implementa. |
| `fs/ioctl.c` | `SYSCALL_DEFINE3(ioctl, ...)` | Entrada da syscall. Obtém o `struct file` do descritor (`CLASS(fd, f)`), chama `security_file_ioctl()`, depois `do_vfs_ioctl()` e, se o comando não for genérico (`-ENOIOCTLCMD`), `vfs_ioctl()`. |
| `fs/ioctl.c` | `do_vfs_ioctl()` | Trata os comandos comuns a qualquer arquivo (`FIOCLEX`, `FIONBIO` etc.). |
| `fs/ioctl.c` | `vfs_ioctl()` | Se `filp->f_op->unlocked_ioctl` for nulo, devolve `-ENOTTY`. Senão, chama o manipulador e converte `-ENOIOCTLCMD` em `-ENOTTY`. |
| `fs/char_dev.c` | `chrdev_open()` | Chamada na abertura de um arquivo de caractere. Encontra o `cdev` pelo `inode->i_rdev` (major:minor) e troca `filp->f_op` pelas operações do driver (`replace_fops`). |
| `drivers/char/misc.c` | `misc_open()` | Para o major 10, procura na lista de dispositivos misc o que tem aquele minor e troca `file->f_op` pelas `fops` registradas (as nossas). |
| `drivers/char/misc.c` | `misc_register()` | Reserva o minor e chama `device_create_with_groups()`, que cria `/dev/zigcalc`. |
| `include/linux/uaccess.h`, `lib/usercopy.c` | `copy_from_user()`, `copy_to_user()`, `_copy_from_user()`, `_copy_to_user()` | Cópia verificada entre os espaços de endereçamento. O `nm -u` do módulo mostra que ele usa as versões `_copy_*_user` exportadas por `lib/usercopy.c`. |
| `arch/x86/entry/entry_64.S`, `arch/x86/entry/syscall_64.c` | `entry_SYSCALL_64`, `do_syscall_64()` | Ponto de entrada da instrução `syscall` e despacho pelo número da chamada. |
| `include/uapi/asm-generic/ioctl.h` | `_IOWR`, `_IOC_NRBITS` (8), `_IOC_TYPEBITS` (8), `_IOC_SIZEBITS` (14) | Codificação dos números de comando. |
| `include/uapi/asm-generic/errno-base.h` | `ENOTTY` 25, `EFAULT` 14, `EDOM` 33, `ERANGE` 34 | Códigos de erro devolvidos ao cliente. |

### 5.2 Arquitetura do Linux

**Espaço de usuário × espaço de kernel.** São dois níveis de privilégio e duas visões da memória. O código de usuário roda no anel 3 e só acessa as páginas do próprio processo. O kernel roda no anel 0, acessa todo o hardware e a memória do sistema, e suas páginas são marcadas como inacessíveis ao modo usuário. Uma falha no modo usuário afeta só aquele processo. No modo kernel, afeta o sistema todo.

**Por que um programa comum não pode executar uma função do kernel?** Porque o processador, no anel 3, gera uma falha de proteção ao tentar executar ou ler páginas do kernel. Além disso, o programa nem sabe onde as funções do kernel estão (KASLR), e mesmo que soubesse, executá-las sem a troca de privilégio quebraria o isolamento. A única porta de entrada é a instrução `syscall`, que salta para um endereço fixado pelo próprio kernel.

**Privilégio durante uma syscall.** A instrução `syscall` muda o nível de privilégio de 3 para 0 e salta para `entry_SYSCALL_64`, cujo endereço está no registrador `MSR_LSTAR`. A entrada salva o estado do usuário em `struct pt_regs` e troca para a pilha do kernel do processo. Ao final, `sysret` (ou `iret`) restaura o estado e volta ao anel 3.

**Função do kernel × chamada de sistema.** Uma chamada de sistema é um ponto de entrada numerado e público (`ioctl` é a número 16 no x86-64), acessível ao usuário pela instrução `syscall`. Uma função do kernel, como `zig_soma` ou `vfs_ioctl`, é só código interno, chamado por outras partes do kernel. Ela não tem número e não aparece no strace.

**Módulo carregável.** É um objeto ELF relocável (`.ko`) ligado ao kernel em execução. O nosso tem `vermagic` 6.18.65-0-lts, depende de símbolos exportados pelo kernel (`misc_register`, `_copy_from_user`) e define `init_module`/`cleanup_module` por meio de `module_init`/`module_exit`.

### 5.3 Comunicação com ioctl

**Por que não precisou de uma syscall nova?** Porque o `ioctl` é um ponto de extensão genérico: a syscall só repassa `(arquivo, comando, argumento)` ao driver dono do arquivo, e o significado do comando é definido pelo driver. Criar uma syscall exigiria alterar a tabela de chamadas e recompilar o kernel. Com o `ioctl`, basta registrar um dispositivo com `unlocked_ioctl`.

**Papel do `ioctl(2)`.** É o canal de controle de dispositivos para operações que não se encaixam em `read`/`write`: envia um comando numerado e um argumento, normalmente o endereço de uma estrutura, para o driver.

**Como o kernel encontra o dispositivo?** O descritor `3` é um índice na tabela de arquivos do processo, que aponta para um `struct file`. Esse `struct file` foi criado no `openat("/dev/zigcalc")`: o inode desse caminho tem o par 10:259, `chrdev_open()` encontrou o driver misc, e `misc_open()` encontrou o nosso `miscdevice` pelo minor 259.

**Como o kernel encontra o `unlocked_ioctl`?** Na abertura, `misc_open()` executa `replace_fops(file, new_fops)`. A partir daí, `file->f_op` aponta para `zigcalc_fops`. No `ioctl`, `vfs_ioctl()` chama `filp->f_op->unlocked_ioctl`, que é `zigcalc_ioctl`.

**Por que ponteiros de usuário exigem tratamento especial?** O valor `0x7ffea0c0b494` é um endereço virtual do processo cliente. Ele pode não estar mapeado, pode apontar para memória do kernel (um processo malicioso tentando ler ou escrever onde não deve) ou pode deixar de ser válido no meio da operação, se outra thread desmapear a página. Com SMAP, o processador inclusive bloqueia o acesso do kernel à memória do usuário fora de janelas explícitas. Usar o ponteiro diretamente poderia causar um Oops ou abrir uma falha de segurança.

**Finalidade de `copy_from_user()` e `copy_to_user()`.** Verificam se o intervalo inteiro está no espaço de usuário (`access_ok`), liberam temporariamente o acesso (`stac`/`clac` com SMAP) e fazem a cópia com tratamento de exceção: se acontecer uma falha de página que não pode ser resolvida, a tabela de exceções do kernel desvia a execução, e a função devolve o número de bytes não copiados, em vez de derrubar o sistema. No teste com ponteiro `0`, `copy_from_user` devolveu diferente de zero, o módulo respondeu `-EFAULT` e o cliente mostrou `Erro: endereço inválido`, sem nenhum aviso no `dmesg` além do nosso log.

**Propagação dos códigos de erro.** `zig_div` devolve `-33`. `zigcalc_ioctl` repassa o valor. `vfs_ioctl` e `SYSCALL_DEFINE3(ioctl)` também. Na saída da syscall, `rax` vale `-33`. No cliente, `std.os.linux.ioctl` devolve esse valor como `usize`, e `std.os.linux.errno()` o reconhece como `E.DOM`. Uma libc faria a mesma conversão, devolvendo `-1` e definindo `errno = EDOM`, que é o que o strace exibe.

### 5.4 Zig e o kernel

**Por que ABI compatível com C?** O kernel e o glue são compilados pelo GCC, que segue a convenção de chamada System V (argumentos em `rdi`, `rsi`..., retorno em `eax`). `export fn` faz o Zig gerar um símbolo global, sem prefixo ou mangling, com essa convenção. `extern struct` garante o mesmo layout de memória de uma `struct` C, enquanto uma `struct` comum do Zig pode reordenar os campos.

**Programa Zig convencional × objeto para o kernel.** Um executável Zig comum é ligado com o código de inicialização, a biblioteca padrão e, em alguns casos, a libc, e pode usar o tratador de pânico, a FPU e chamadas de sistema. O objeto para o kernel é só um `.o` relocável (`build-obj`), compilado para `freestanding`, com o modelo de memória do kernel, sem red zone, sem SSE, sem protetor de pilha e sem dependências externas. Quem faz a ligação final é o Kbuild.

**Biblioteca padrão no kernel.** Boa parte da `std` pressupõe um sistema operacional por baixo: alocadores que pedem memória com `mmap`, entrada e saída por syscalls, threads, o tratador de pânico que imprime e encerra o processo e as verificações de segurança que chamam esse tratador. Dentro do kernel não existe "o sistema" para chamar, a memória vem de `kmalloc`, um pânico derrubaria a máquina e a FPU não pode ser usada. Por isso o código do módulo usa só funções nativas do compilador (`@addWithOverflow`, `@divTrunc`). A `std` aparece apenas nos blocos de teste, que não entram no objeto do kernel.

**Como o Kbuild incorpora o objeto Zig.** Pela regra própria `cmd_zig` (seção 3.4). Para o Kbuild, `zigcalc_zig.o` é um objeto como outro qualquer da lista `zigcalc-y`: entra no `ld -r` que gera `zigcalc.o`, passa pelo `objtool` e pelo `modpost` e termina dentro do `zigcalc.ko`, como mostra o `nm`.

**Dificuldades da integração.** Estão descritas na seção 6.

### 5.5 Segurança e estabilidade

**Acesso a uma posição inválida de memória.** No modo kernel, isso gera um Oops: o kernel mata a tarefa atual, mas pode ficar instável (locks presos, estruturas corrompidas). Se acontecer em contexto de interrupção, ou com `panic_on_oops`, a máquina inteira para. Escrever num endereço válido, mas errado, é pior ainda: corrompe dados do kernel silenciosamente.

**Falha no cliente × falha no módulo.** Se o cliente acessar memória inválida, recebe `SIGSEGV`, e só aquele processo termina. Se o módulo fizer o mesmo, a falha acontece com privilégio total, dentro do espaço de endereços compartilhado por todos os processos.

**Cuidados no desenvolvimento de módulos.** Não há isolamento de memória entre o módulo e o kernel, não há biblioteca padrão nem tratador de exceções, o código pode ser interrompido e executado em paralelo em vários núcleos, e erros podem exigir reiniciar a máquina. Por isso os testes foram feitos numa VM descartável, todos os dados do usuário passam por `copy_*_user`, e todos os caminhos de erro são tratados.

**Dois processos ao mesmo tempo.** `unlocked_ioctl` é chamado sem nenhum lock global, então duas chamadas podem executar `zigcalc_ioctl` ao mesmo tempo em núcleos diferentes. O módulo é seguro nessa situação porque cada chamada usa a própria `struct zigcalc_req` na pilha, as funções Zig não têm estado, e o único dado compartilhado, o contador, é atômico. O teste com 200 clientes simultâneos numa VM com 4 núcleos produziu os 200 resultados corretos, e o contador terminou em 215, exatamente o número de requisições.

## 6. Dificuldades encontradas

1. **A regra `_shipped` não existe mais.** A forma tradicional de incluir um objeto pronto num módulo era o arquivo `nome.o_shipped`. No Kbuild do kernel 6.18 essa regra genérica não existe mais (`No rule to make target 'zigcalc_zig.o'`). A solução foi escrever a regra `cmd_zig` dentro do próprio `Kbuild`, o que também deixou a compilação do Zig visível na saída do make.
2. **Tabela de saltos e IBT.** Na primeira versão, `zigcalc_executar` usava um `switch`, e o LLVM o transformou numa tabela de saltos (um `jmp` indireto para endereços guardados em `.rodata`). O objtool acusou `indirect jump found in MITIGATION_RETPOLINE build` e `data relocation to !ENDBR`. O kernel do Alpine tem `CONFIG_X86_KERNEL_IBT=y`: numa CPU com IBT, um salto indireto para um destino sem a instrução `endbr64` gera uma exceção de controle de proteção e derruba o kernel. O Zig 0.16.0 não tem uma opção `-fno-jump-tables`. Trocar o `switch` por uma cadeia de `if` não resolveu, porque o LLVM gerou a mesma tabela. A solução foi habilitar os recursos de CPU `retpoline_indirect_branches`, `retpoline_indirect_calls` e `retpoline_external_thunk`, com os quais o LLVM não gera tabelas de saltos. Depois disso, o objeto Zig ficou com zero saltos indiretos. A CPU virtual usada nos testes não tem IBT, então essa correção foi confirmada pelo objtool e pela desmontagem, não por um teste em hardware com IBT.
3. **Return thunks (limitação que permaneceu).** O kernel é compilado com `CONFIG_MITIGATION_RETHUNK`, que troca cada `ret` por um salto para `__x86_return_thunk` (mitigação de Retbleed/SRSO). O GCC faz isso com `-mfunction-return=thunk-extern`, mas o Zig 0.16.0 não oferece essa opção, então as funções Zig terminam com um `ret` comum, e o objtool avisa `'naked' return found`. O módulo carrega e funciona, mas essas cinco funções ficam sem essa mitigação. Uma solução definitiva dependeria de suporte do compilador Zig.
4. **Protetor de pilha.** O kernel usa o próprio canário (`__ref_stack_chk_guard`, visível no `nm -u`, vindo do código C). O protetor do Zig não é compatível, então foi desligado no objeto Zig, que não tem buffers na pilha.
5. **Assinatura de módulos.** Sem a chave de assinatura do kernel do Alpine, o módulo não pode ser assinado. O kernel aceita o módulo porque `CONFIG_MODULE_SIG_FORCE` está desligado, mas registra o "taint".
6. **Ambiente.** Carregar um módulo em teste no kernel da própria máquina é arriscado. Usamos uma VM QEMU/KVM bootando o kernel LTS do Alpine, que é descartada ao final, e um script (`tests/vm.sh`) que repete o procedimento.

## 7. Conclusões

O módulo cumpre o contrato do enunciado: é carregado dinamicamente, cria `/dev/zigcalc`, recebe requisições por `ioctl(2)`, executa as quatro operações em Zig dentro do kernel, devolve `-EDOM`, `-ERANGE`, `-ENOTTY` e `-EFAULT` nos casos previstos, aguenta clientes simultâneos e é descarregado sem deixar falhas no `dmesg`. Tudo isso sem uma syscall nova.

O trabalho mostrou que o `ioctl` é a porta de extensão que torna isso possível: a syscall é genérica, e quem dá significado ao comando é o driver encontrado a partir do descritor. Também ficou claro o custo de usar uma linguagem diferente de C no kernel. O Zig gera código objeto compatível, mas é preciso reproduzir manualmente as restrições que o Kbuild aplica ao GCC (modelo de memória, sem FPU, sem red zone, sem tabelas de saltos), e ainda falta suporte a algumas mitigações do kernel, como os return thunks.

## 8. Referências

- Linux 6.18: `fs/ioctl.c`, `fs/char_dev.c`, `drivers/char/misc.c`, `lib/usercopy.c`, `arch/x86/entry/entry_64.S`, `arch/x86/entry/syscall_64.c`, `include/linux/fs.h`, `include/linux/miscdevice.h`, `include/linux/uaccess.h`, `include/uapi/asm-generic/ioctl.h`. https://github.com/torvalds/linux/tree/v6.18
- Documentação do kernel: "Building External Modules" e "ioctl based interfaces". https://docs.kernel.org/kbuild/modules.html e https://docs.kernel.org/driver-api/ioctl.html
- `ioctl(2)`, Linux manual page. https://man7.org/linux/man-pages/man2/ioctl.2.html
- Documentação do Zig 0.16.0 (`@addWithOverflow`, `@subWithOverflow`, `@mulWithOverflow`, `@divTrunc`, `export`, `extern struct`). https://ziglang.org/documentation/0.16.0/
- strace. https://strace.io
- Alpine Linux: pacotes `linux-lts`, `linux-lts-dev`. https://pkgs.alpinelinux.org
