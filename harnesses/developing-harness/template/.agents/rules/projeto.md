---
trigger: always_on
---

# Regras deste projeto

<!-- Preenchido por /start ou pelo CLI ray. Apague comentários ao configurar. -->

| Campo | Valor |
| :--- | :--- |
| **Projeto** | `<nome>` |
| **Estágio** | `greenfield` \| `ativo` \| `manutencao` |
| **Idioma — chat** | `pt-BR` \| `en` |
| **Idioma — docs, issues e PRs** | `pt-BR` \| `en` |
| **Idioma — código e UI** | `en` \| `pt-BR` |
| **Modo de tarefas** | `github` \| `local` |
| **Repositório GitHub** | `<owner/repo ou —>` |
| **Entrega na `main`** | `pr-squash` \| `local-squash` |
| **Paralelismo (WIP)** | `3` leves / `1` pesado |
| **Teto de contexto (Antigravity, tokens)** | `200000` |

## Fora de escopo (não tocar sem aprovação)
- `<ex: pasta legado/, infra de produção>`

## Regras específicas do projeto
- `<ex: contrato OpenAPI exportado pelo build; clientes gerados não são editados à mão>`
