# Ralph scripts no Windows (PowerShell)

Os scripts `.sh` foram convertidos para PowerShell (`.ps1`) para rodar nativamente no Windows.

## Requisitos

- **PowerShell 5.1 ou 7+** (já vem no Windows)
- **Git** instalado e no PATH
- **cursor-agent** CLI instalado: [cursor.com/install](https://cursor.com/install)

## Scripts disponíveis

| Script | Descrição |
|--------|-----------|
| `init-ralph.ps1` | Inicializa Ralph no projeto (cria RALPH_TASK.md, .ralph/, etc.) |
| `ralph-setup.ps1` | Modo interativo: pergunta modelo, iterações, branch, PR e inicia o loop |
| `ralph-loop.ps1` | Loop em linha de comando com parâmetros |
| `ralph-once.ps1` | Roda **uma** iteração e para (útil para testar a tarefa) |

## Uso rápido

```powershell
# 1. Na raiz do projeto, inicializar (se ainda não fez)
cd D:\nebula\backend
.\.cursor\ralph-scripts\init-ralph.ps1

# 2. Editar RALPH_TASK.md com a tarefa e critérios

# 3. Modo interativo (recomendado)
.\.cursor\ralph-scripts\ralph-setup.ps1

# Ou loop direto com parâmetros
.\.cursor\ralph-scripts\ralph-loop.ps1 -Iterations 20 -Model "opus-4.5-thinking" -Yes

# Com branch e PR
.\.cursor\ralph-scripts\ralph-loop.ps1 -Branch "feature/ralph" -PR -Yes

# Uma iteração só (testar antes do loop)
.\.cursor\ralph-scripts\ralph-once.ps1
```

## Parâmetros do ralph-loop.ps1

- **-Iterations** N — máximo de iterações (padrão: 20)
- **-Model** "nome" — modelo a usar (padrão: opus-4.5-thinking)
- **-Branch** "nome" — criar/usar branch
- **-PR** — abrir PR ao terminar (requer -Branch)
- **-Yes** — não pedir confirmação (para scripts)
- **-Workspace** "C:\caminho" — pasta do projeto (padrão: diretório atual)

## Política de execução

Se aparecer erro de execução de scripts:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

## Acompanhar progresso

```powershell
Get-Content .ralph\activity.log -Wait -Tail 20
```

## Diferenças em relação aos .sh

- **gum** não é usado no Windows; o `ralph-setup.ps1` usa apenas `Read-Host`.
- **Modo paralelo** (vários agentes com worktrees) não foi portado; use os scripts `.sh` no WSL/Git Bash se precisar.
- **jq** não é necessário; o parser de stream usa `ConvertFrom-Json` do PowerShell.

Para uso completo (incluindo paralelo e gum), use WSL ou Git Bash e os scripts `.sh`.
