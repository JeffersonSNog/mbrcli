# mbrcli — Interpretador de MBR em Zig

## Objetivo

O `mbrcli` lê o primeiro setor (512 bytes) de uma imagem binária de disco, interpreta o Master Boot Record (MBR) diretamente a partir dos bytes e apresenta um relatório com a assinatura, o identificador do disco, as quatro entradas primárias da tabela de partições e diagnósticos de inconsistências.

A ferramenta é **somente leitura**: não modifica imagens, não escreve em partições e não deve ser usada com dispositivos de bloco reais (`/dev/sda`, `/dev/nvme0n1` etc.). Arquivos que não são regulares são recusados.

## Requisitos

- Zig **0.16.0** (exatamente esta versão)
- Nenhuma dependência externa, biblioteca C ou utilitário do sistema (`fdisk`, `parted`, `lsblk`)
- Não exige privilégios administrativos

## Compilação

```bash
zig build
```

O executável é gerado em `zig-out/bin/mbrcli`.

## Execução

```bash
zig-out/bin/mbrcli caminho/para/disco.img
```

Ou pelo sistema de build:

```bash
zig build run -- fixtures/valid-mbr.img
```

Códigos de saída:

| Código | Significado |
|---|---|
| 0 | MBR válido, sem inconsistências |
| 1 | Erro de leitura (arquivo inexistente, sem permissão, não regular, menor que 512 bytes) ou assinatura inválida |
| 2 | Uso incorreto (sem argumentos ou argumentos inválidos) |
| 3 | MBR interpretado, mas com inconsistências diagnosticadas |

## Testes

```bash
zig build test --summary all
```

Os testes constroem os setores MBR em memória (e arquivos temporários em `.zig-cache/tmp`), sem depender de nenhum dispositivo físico. Cobertura:

| Caso | Arquivo |
|---|---|
| Conversão little-endian | `tests/mbr_test.zig` |
| MBR válido sem partições | `tests/mbr_test.zig`, `tests/partition_test.zig`, `tests/validation_test.zig` |
| Assinatura inválida | `tests/mbr_test.zig` |
| Arquivo truncado | `tests/mbr_test.zig` |
| Arquivo inexistente | `tests/mbr_test.zig` |
| Uma partição válida | `tests/partition_test.zig`, `tests/validation_test.zig` |
| Quatro entradas de partição | `tests/partition_test.zig`, `tests/validation_test.zig` |
| Tipos conhecidos, desconhecidos, estendida e GPT protetor | `tests/partition_test.zig` |
| Entrada não vazia com zero setores | `tests/partition_test.zig`, `tests/validation_test.zig` |
| Cálculos com valores máximos de 32 bits | `tests/partition_test.zig`, `tests/validation_test.zig` |
| Flag de boot inesperada | `tests/validation_test.zig` |
| Intervalos sobrepostos | `tests/validation_test.zig` |
| Partição que termina além da imagem | `tests/validation_test.zig` |
| Intervalo que inclui o setor 0 | `tests/validation_test.zig` |

## Imagens de exemplo

A pasta `fixtures/` contém imagens pequenas para demonstração. Elas podem ser recriadas com:

```bash
zig build fixtures
```

| Arquivo | Conteúdo |
|---|---|
| `valid-empty.img` | MBR válido sem partições |
| `valid-mbr.img` | Duas partições válidas (Linux e NTFS) |
| `four-partitions.img` | Quatro entradas, incluindo estendida e tipo desconhecido |
| `gpt-protective.img` | MBR protetor de GPT (0xEE) |
| `invalid-signature.img` | Assinatura `00 00` |
| `overlapping.img` | Duas partições sobrepostas |
| `beyond-end.img` | Partição que ultrapassa o fim da imagem |
| `malformed.img` | Flag de boot inválida, setor 0 incluído e entrada com zero setores |
| `truncated.img` | Arquivo com apenas 100 bytes |

## Exemplos de saída

### MBR válido

```
$ mbrcli fixtures/valid-mbr.img
MBR Inspector
Arquivo: fixtures/valid-mbr.img
Tamanho da imagem: 4194304 bytes
Assinatura: válida (55 AA)
Identificador do disco: 0xA1B2C3D4

Partição 1
  Inicializável: sim
  Tipo: 0x83 (Linux)
  Classe: dados
  CHS inicial: 1023/254/63
  CHS final: 1023/254/63
  LBA inicial: 2048
  LBA final: 4095
  Setores: 2048
  Offset inicial: 1048576 bytes
  Tamanho: 1048576 bytes (1.00 MiB)

Partição 2
  Inicializável: não
  Tipo: 0x07 (HPFS/NTFS/exFAT)
  Classe: dados
  CHS inicial: 1023/254/63
  CHS final: 1023/254/63
  LBA inicial: 4096
  LBA final: 6143
  Setores: 2048
  Offset inicial: 2097152 bytes
  Tamanho: 1048576 bytes (1.00 MiB)

Partições 3 e 4: vazias

Diagnósticos
  Nenhuma inconsistência encontrada.
```

### Assinatura inválida

```
$ mbrcli fixtures/invalid-signature.img
MBR Inspector
Arquivo: fixtures/invalid-signature.img
Tamanho da imagem: 1048576 bytes
Assinatura: inválida (00 00, esperado 55 AA)
Identificador do disco: 0xDEADBEEF

Erro: assinatura MBR ausente ou incorreta; a tabela de partições não foi interpretada.
```

### Partições sobrepostas

```
$ mbrcli fixtures/overlapping.img
...
Diagnósticos
  [erro] Partições 1 e 2: intervalos LBA sobrepostos
```

### Partição além do fim da imagem

```
$ mbrcli fixtures/beyond-end.img
...
Diagnósticos
  [erro] Partição 1: termina no byte 5242880, além do fim da imagem (2097152 bytes)
```

### Imagem malformada

```
$ mbrcli fixtures/malformed.img
...
Diagnósticos
  [aviso] Partição 1: flag de boot inesperada 0x7F (esperado 0x00 ou 0x80)
  [erro] Partição 1: intervalo LBA inclui o setor 0 (MBR)
  [aviso] Partição 2: entrada preenchida com número de setores igual a zero
```

### MBR protetor de GPT

```
$ mbrcli fixtures/gpt-protective.img
...
Partição 1
  Inicializável: não
  Tipo: 0xEE (GPT protetor)
  Classe: MBR protetor de GPT (tabela GPT não interpretada)
...
```

### Erros de entrada

```
$ mbrcli
Erro: argumentos inválidos.
Uso: mbrcli caminho/para/disco.img

$ mbrcli nada.img
Erro: nada.img: arquivo não encontrado

$ mbrcli fixtures/truncated.img
Erro: fixtures/truncated.img: arquivo menor que 512 bytes, MBR incompleto
```

## Estrutura

```
mbr-cli/
├── build.zig
├── build.zig.zon
├── README.md
├── src/
│   ├── main.zig          interface de linha de comando
│   ├── mbr.zig           leitura do arquivo, little-endian, assinatura e identificador
│   ├── partition.zig     decodificação das entradas, tipos, cálculos e relatório
│   └── validation.zig    diagnósticos de consistência
├── tests/
│   ├── helpers.zig
│   ├── mbr_test.zig
│   ├── partition_test.zig
│   └── validation_test.zig
├── repl/
│   └── main.zig      REPL que executa comandos e imprime o status
├── tools/
│   └── fixtures.zig      gerador das imagens de exemplo
└── fixtures/
```

## Decisões de implementação

- **Leitura parcial:** o arquivo é aberto em modo `read_only` com `std.Io.Dir.openFile` e apenas os 512 primeiros bytes são lidos com `readPositionalAll`. O tamanho total vem de `stat`, sem carregar a imagem em memória.
- **Somente arquivos regulares:** se `stat` não indicar arquivo regular, a leitura é recusada, o que impede abrir diretórios e dispositivos.
- **Little-endian manual:** `readU16Le` e `readU32Le` montam os inteiros com deslocamentos de bits (`b0 | b1<<8 | b2<<16 | b3<<24`), independentemente da arquitetura da máquina.
- **Sem cast de struct sobre os bytes:** cada campo é lido por offset. Converter os 16 bytes diretamente em uma `struct` dependeria de alinhamento, padding e da ordem de bytes da máquina, e os campos de 32 bits começam em offsets não alinhados.
- **Aritmética em 64 bits:** LBA e setores são `u32`, mas todos os cálculos (offset em bytes, tamanho, LBA final, fim em bytes) são feitos em `u64`. O maior resultado possível, `(2³² − 1 + 2³² − 1) × 512`, cabe com folga em `u64`.
- **Entrada vazia:** somente uma entrada com os 16 bytes iguais a zero é considerada vazia. Uma entrada com qualquer byte não nulo é exibida e validada, mesmo que tenha zero setores.
- **Classes de entrada:** `0x05`, `0x0F` e `0x85` são classificadas como estendidas e `0xEE` como MBR protetor de GPT. Elas são exibidas, mas não entram na verificação de sobreposição entre partições de dados. EBRs e a tabela GPT não são interpretados.
- **Tipos desconhecidos:** o código hexadecimal é sempre exibido; quando não há nome conhecido, aparece "desconhecido", sem gerar erro.
- **Assinatura inválida:** o cabeçalho é exibido, mas a tabela não é interpretada, já que os dados não podem ser considerados um MBR.
- **Entrada não confiável:** nenhum valor lido do arquivo é usado como índice ou tamanho de buffer. Os diagnósticos ficam em um array fixo, cujo limite máximo é conhecido (4 entradas × 4 verificações + 6 pares de sobreposição).

## Verificações realizadas

| Verificação | Nível |
|---|---|
| Arquivo inexistente, sem permissão, não regular ou menor que 512 bytes | erro fatal |
| Assinatura diferente de `55 AA` nos offsets 510–511 | erro fatal |
| Flag de boot diferente de `0x00` e `0x80` | aviso |
| Entrada não vazia com número de setores igual a zero | aviso |
| Intervalo LBA que começa no setor 0 (sobrescreveria o MBR) | erro |
| Partição cujo fim `(LBA inicial + setores) × 512` ultrapassa o tamanho do arquivo | erro |
| Sobreposição de intervalos entre partições primárias de dados | erro |

## REPL

Além do `mbrcli`, o repositório contém um REPL simples em `repl/main.zig`. Ele lê uma linha, executa o comando como um processo filho, espera o processo terminar e imprime o status. O comando `sair` (ou o fim da entrada) encerra o programa.

```bash
zig build repl
```

```
> echo ola
ola
status: .{ .exited = 0 }
> false
status: .{ .exited = 1 }
> comandoquenaoexiste
sh: 1: comandoquenaoexiste: not found
status: .{ .exited = 127 }
> kill -9 $$
status: .{ .signal = .KILL }
> sair
```

- **`spawn` e `wait` em vez de `exec`:** o equivalente ao `exec` no Zig 0.16 é `std.process.replace`, que substitui o programa atual e encerraria o REPL no primeiro comando. Por isso o comando roda em um processo filho e o REPL espera ele terminar.
- **`sh -c`:** o shell separa os argumentos e entende pipes, redirecionamentos e variáveis. É preciso ter `sh` no PATH.
- **Status:** `wait` devolve `.exited` (código de saída), `.signal` (morto por sinal), `.stopped` (pausado) ou `.unknown`.
- **Linhas longas:** uma linha maior que 1024 bytes é descartada com uma mensagem de erro, e o REPL continua.
- **Limitação:** `cd` não muda a pasta do REPL, porque roda em um processo filho que termina em seguida.

## Integrantes e responsabilidades

| Integrante | Responsabilidades |
|---|---|
| Jefferson Santana | Marco 1 — leitura binária, assinatura, identificador do disco, CLI e testes iniciais; REPL: loop de leitura e comando `sair` |
| Lucas de Pinho | Marco 2 — decodificação das entradas, tabela de tipos, cálculos, relatório e testes; REPL: execução dos comandos com `spawn` e `wait` |
| João Pedro Ferreira Rocha | Marco 3 — validações, testes de consistência, imagens de exemplo e README; REPL: status do processo e tratamento de erros |
