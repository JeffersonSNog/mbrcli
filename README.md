# mbrcli: trabalhos de Sistemas Operacionais em Zig

Repositório do grupo com os trabalhos da disciplina, todos feitos em Zig 0.16.0.

| Trabalho | Onde está | Resumo |
|---|---|---|
| Interpretador de MBR | `main`: `src/`, `tests/`, `fixtures/`, `tools/` | Lê os 512 bytes iniciais de uma imagem de disco e mostra a assinatura, o identificador do disco, as 4 partições primárias e as inconsistências encontradas. Somente leitura. |
| REPL | `main`: `repl/` | Lê um comando, executa-o num processo filho com `sh -c`, espera terminar e imprime o status. `sair` encerra. |
| Shell (zigsh) | `main`: `zigsh/` | Shell com prompt, comandos internos (`cd`, `pwd`, `exit`, `help`), execução de programas externos, redirecionamento, pipeline e segundo plano. Detalhes em `zigsh/README.md`. |
| Chamadas de sistema (strace) | branch `strace-shell`: `strace-shell/pacote-entrega.tar.age` | Rastreio do zigsh com `strace -f` em 6 cenários, com relatório. A entrega está assinada com Minisign e cifrada com age para o professor e os integrantes. |
| Módulo do kernel | branch `zig-kernel-ioctl`: `zig-kernel-ioctl/` | Módulo `zigcalc.ko` que cria o dispositivo `/dev/zigcalc`. As operações chegam por `ioctl`, o glue em C repassa para funções em Zig com verificação de overflow, e um cliente em Zig faz as chamadas. Detalhes em `zig-kernel-ioctl/README.md`. |

## Como rodar

```bash
zig build                      # compila o mbrcli
zig build run -- fixtures/valid-mbr.img
zig build test --summary all   # testes do mbrcli e do parser do zigsh
zig build repl                 # REPL
zig build zigsh                # shell (Linux)
zig build fixtures             # recria as imagens de exemplo
```

O módulo do kernel é compilado e testado no Alpine, como descrito em `zig-kernel-ioctl/README.md`.

## Integrantes e responsabilidades

| Integrante | MBR | REPL | Shell | Strace | Kernel |
|---|---|---|---|---|---|
| Jefferson Santana | Leitura binária, assinatura, identificador e CLI | Loop de leitura e `sair` | Comandos internos | Chave Minisign, empacotamento, assinatura, cifragem e publicação | Dispositivo, `ioctl`, cópia entre espaços e Kbuild |
| Lucas de Pinho | Entradas, tipos, cálculos e relatório | Execução com `spawn` e `wait` | Parser e execução de comandos | Chave age e teste do pacote | Funções em Zig, overflow e testes |
| João Pedro Ferreira Rocha | Validações, imagens de exemplo e testes | Status do processo e erros | Pipeline, segundo plano e README | Chave age e teste do pacote | Cliente, testes, README e relatório |
