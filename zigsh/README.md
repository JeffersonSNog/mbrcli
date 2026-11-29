# zigsh: shell minimalista em Zig 0.16

O `zigsh` é um interpretador de comandos para Linux. Ele mostra um prompt com o diretório atual, lê uma linha, separa os argumentos e os operadores, executa os comandos internos no próprio processo e os demais como processos filhos, com redirecionamento de E/S, pipeline e execução em segundo plano.

## Compilação e execução

No Linux, a partir da raiz do repositório:

```bash
zig build zigsh
```

No Windows, compile para Linux e rode pelo WSL:

```bash
zig build -Dtarget=x86_64-linux-musl
wsl ./zig-out/bin/zigsh
```

Testes do parser (junto com os testes do `mbrcli`):

```bash
zig build test --summary all
```

## Arquivos

| Arquivo | Responsabilidade |
|---|---|
| `zigsh/main.zig` | Ciclo REPL, prompt com o diretório atual, leitura da linha e EOF |
| `zigsh/builtins.zig` | Comandos internos `cd`, `pwd`, `help` e `exit` |
| `zigsh/parser.zig` | Tokenização por espaço, aspas e operadores `>`, `2>`, `<`, `\|` e `&` |
| `zigsh/executor.zig` | Processos filhos, redirecionamentos, pipeline e segundo plano |
| `tests/zigsh_parser_test.zig` | Testes automatizados do parser |

## Uso

| Entrada | Efeito |
|---|---|
| `cd [diretório]` | Muda o diretório do shell. Sem argumento, vai para `HOME` |
| `pwd` | Mostra o diretório atual |
| `help` | Lista os comandos internos e os operadores |
| `exit [código]` | Encerra o shell com o código informado (padrão 0) |
| `cmd > arquivo` | Saída padrão do comando vai para o arquivo |
| `cmd 2> arquivo` | Saída de erros do comando vai para o arquivo |
| `cmd < arquivo` | Entrada padrão do comando vem do arquivo |
| `cmd1 \| cmd2 \| ...` | Saída de cada comando vai para a entrada do próximo |
| `cmd &` | Executa em segundo plano e volta ao prompt na hora |
| `Ctrl+D` | Encerra o shell |

## Roteiro de testes

Saídas obtidas no Linux (Ubuntu 24.04). O teste foi feito numa pasta temporária, cujo caminho foi trocado por `/home/aluno` nos exemplos.

### Teste A: comandos internos

```
zigsh [/home/aluno]> pwd
/home/aluno
zigsh [/home/aluno]> cd /tmp
zigsh [/tmp]> pwd
/tmp
zigsh [/tmp]> help
zigsh - shell minimalista
...
zigsh [/tmp]> exit 0
```

### Teste B: redirecionamento de saída

```
zigsh [/tmp]> /bin/echo "Teste de criacao de arquivo pelo shell zigsh" > saida.txt
zigsh [/tmp]> /bin/cat saida.txt
Teste de criacao de arquivo pelo shell zigsh
```

### Teste C: redirecionamento de erro

```
zigsh [/tmp]> /bin/ls /caminho_inexistente 2> erros.log
zigsh [/tmp]> /bin/cat erros.log
/bin/ls: cannot access '/caminho_inexistente': No such file or directory
```

### Teste D: redirecionamento de entrada

```
zigsh [/tmp]> /bin/grep "Teste" < saida.txt
Teste de criacao de arquivo pelo shell zigsh
```

### Teste E: segundo plano

```
zigsh [/tmp]> /bin/sleep 5 &
[Processo disparado em segundo plano] pid 871
zigsh [/tmp]> pwd
/tmp
...
[871] concluído
zigsh [/tmp]>
```

### Teste F: pipeline

```
zigsh [/tmp]> /usr/bin/printf "Linha 1\nLinha 2\nAlvo 123\n" | /bin/grep "Alvo"
Alvo 123
zigsh [/tmp]> /bin/cat saida.txt | /usr/bin/tr a-z A-Z | /usr/bin/wc -w
8
```

Com `/bin/echo "Linha 1\nLinha 2\nAlvo 123"`, a saída é `Linha 1\nLinha 2\nAlvo 123` em uma linha só, porque o `/bin/echo` do Linux não interpreta `\n` sem a opção `-e`. O bash se comporta da mesma forma. O `printf` interpreta `\n`, por isso mostra só `Alvo 123`.

### Erros tratados

```
zigsh [/tmp]> comandoquenaoexiste
zigsh: comandoquenaoexiste: comando não encontrado
zigsh [/tmp]> /bin/cat < nao_existe.txt
zigsh: nao_existe.txt: arquivo ou diretório não encontrado
zigsh [/tmp]> cd /nao/existe
zigsh: cd: /nao/existe: arquivo ou diretório não encontrado
zigsh [/tmp]> /bin/ls >
zigsh: falta o nome do arquivo após o redirecionamento
zigsh [/tmp]> | /bin/wc
zigsh: comando vazio antes ou depois de um operador
zigsh [/tmp]> /bin/sleep 1 & /bin/ls
zigsh: o operador & só pode aparecer no final do comando
zigsh [/tmp]> /bin/echo "sem fim
zigsh: aspas sem fechamento
```

## Decisões de implementação

- **APIs do Zig 0.16:** o esqueleto do enunciado usa funções de versões anteriores. Foram usados os equivalentes atuais:

| Enunciado | Zig 0.16 |
|---|---|
| `std.io.getStdIn().reader()` | `std.Io.File.stdin().readerStreaming(io, &buffer)` |
| `std.io.getStdOut().writer()` | `std.Io.File.stdout().writerStreaming(io, &buffer)` |
| `std.process.changeCurDir()` | `std.process.setCurrentPath(io, caminho)` |
| `getCwd` | `std.process.currentPath(io, &buffer)` |
| `std.fs.cwd()` | `std.Io.Dir.cwd()` |
| `std.process.Child.init` + `spawn` | `std.process.spawn(io, opções)`, que devolve um `std.process.Child` |
| `stdin_behavior`, `stdout_behavior`, `stderr_behavior` | campos `stdin`, `stdout` e `stderr` com `.inherit`, `.file` ou `.pipe` |
| `ArrayList.init(allocator)` | `std.ArrayList(T) = .empty`, passando o alocador em cada chamada |

- **Redirecionamento:** o arquivo é aberto (`<`) ou criado (`>`, `2>`) pelo shell e entregue ao filho como `.file`. O sistema operacional faz a transferência dos dados diretamente, sem cópia pelo shell. O shell fecha a sua cópia do arquivo depois do `spawn`.
- **Pipeline:** cada comando, exceto o último, é criado com `stdout = .pipe`. A ponta de leitura desse pipe é entregue como `stdin` do comando seguinte e depois fechada no shell, para que o próximo comando receba EOF quando o anterior terminar. O shell espera todos os processos com `wait`. Funciona com qualquer quantidade de comandos.
- **Segundo plano:** com `&`, o shell não chama `wait`. Os PIDs ficam numa lista e, antes de cada prompt, o shell consulta `waitpid` com `WNOHANG` para recolher os que terminaram, evitando processos zumbis, e avisa `[pid] concluído`.
- **Aspas:** texto entre aspas simples ou duplas vira um argumento só, sem as aspas. Um operador entre aspas, como `">"`, é tratado como texto comum.
- **Memória:** cada linha usa um `ArenaAllocator` que é zerado a cada volta do REPL.
- **Linhas longas:** uma linha maior que 4096 bytes é descartada com mensagem de erro, e o shell continua.

## Limitações

- Os operadores precisam estar separados por espaço: `ls > a.txt` funciona, `ls>a.txt` não.
- Comandos internos ignoram redirecionamentos e não participam de pipelines.
- Não há variáveis de ambiente (`$HOME`), curingas (`*.txt`) nem `>>`.
- O recolhimento dos processos em segundo plano usa `waitpid` do Linux; em outros sistemas os processos são disparados, mas não são recolhidos.
