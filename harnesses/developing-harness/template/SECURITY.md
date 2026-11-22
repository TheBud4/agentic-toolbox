# Segurança — regras do projeto

> Precedência máxima neste repositório. Em conflito, vale a ordem:
> `Correção → Segurança → Performance → Conveniência`.

- **`[MUST]`:** obrigatório. Exceção exige aprovação explícita no PR e issue de acompanhamento se tiver prazo.
- **`[SHOULD]`:** recomendado. Desvio exige justificativa escrita no PR.

## Código gerado por IA

- **`[MUST]`** Nunca assuma que código gerado é seguro. Revise antes do merge: autenticação, autorização, validação, segredos, erros, logs, dependências e chamadas externas.

## Zero Trust e validação

- **`[MUST]`** Trate todo dado externo como malicioso até validar (HTTP, query, formulários, uploads, cookies, storage, env vars, webhooks, respostas de terceiros).
- **`[MUST]`** Valide sempre no servidor; validação no cliente é apenas UX.
- **`[MUST]`** Use consultas parametrizadas ou query builder. Nunca concatene entrada externa em SQL ou comando de shell.
- **`[MUST]`** Escape a saída conforme o destino (HTML, URL, SQL, shell). Para comandos de sistema, use lista fechada de permitidos.

## Segredos

- **`[MUST]`** Zero segredo em arquivo versionado (chaves, tokens, senhas, strings de conexão). Use variáveis de ambiente ou cofre.
- **`[MUST]`** Coloque `.env` e arquivos locais de segredo no `.gitignore` antes do primeiro commit.
- **`[MUST]`** Leia segredos apenas no servidor, nunca em código de cliente.
- **`[SHOULD]`** Rode scanner de segredos no CI (além do `.harness/bin/check-secrets.sh`).

## Autenticação e autorização

- **`[MUST]`** Toda rota não pública verifica autenticação.
- **`[MUST]`** Verifique autorização **por objeto** (teste de IDOR: este usuário pode acessar *este* registro?), não apenas por papel.
- **`[MUST]`** Canais fora do middleware HTTP (WebSocket, filas, jobs, webhooks) verificam autenticação/assinatura por conta própria.

## Logs e erros

- **`[MUST]`** Nunca logue segredo, credencial, token ou dado pessoal (PII) em texto plano.
- **`[MUST]`** Erro retornado ao usuário não expõe stack trace, query, caminho local nem detalhe de infraestrutura.
- **`[SHOULD]`** Mantenha lista de campos redigidos no logger ao adicionar campos sensíveis.

## Dependências e CI/CD

- **`[MUST]`** Mantenha lockfile versionado.
- **`[MUST]`** Confira o nome de cada pacote novo **caractere a caractere** contra typosquatting antes de instalar. Prefira libs mantidas com poucas dependências transitivas.
- **`[MUST]`** Segredos de pipeline vêm do cofre do provedor, nunca do YAML do workflow.
- **`[MUST]`** Build de produção não contém rotas de debug nem source maps públicos.
- **`[SHOULD]`** Auditoria de vulnerabilidades no CI deve reprovar o build.

## Checklist de PR

- [ ] Sem segredo hardcoded nem vazamento de PII em logs
- [ ] Validação de entrada no servidor e queries parametrizadas
- [ ] AuthN + AuthZ por objeto (IDOR) e validação de assinatura em webhooks
- [ ] Dependências revisadas, conferidas contra typosquatting e lockfile atualizado
- [ ] Sem código de debug em caminho de produção; build, lint e testes verdes

## Resposta a vazamento de segredo

Se um segredo vazar, assuma comprometimento (limpar histórico Git não basta):
1. Revogue a credencial imediatamente.
2. Rotacione o segredo e atualize os ambientes.
3. Audite logs de acesso e registre o incidente.
