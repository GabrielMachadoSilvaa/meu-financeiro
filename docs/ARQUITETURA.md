# Meu Financeiro — Arquitetura (Fase 1)

Sistema de gestão financeira pessoal, de um único proprietário, com versão Web e Android
a partir do mesmo código Flutter, dados no Supabase (PostgreSQL).

## 1. Ambiente analisado (03/12/2026)

| Item | Situação |
|---|---|
| Windows 11 Pro, 16 GB RAM, 31,9 GB livres no C: | ok |
| Git 2.56, Node 26, Chrome, Edge, adb | instalados |
| Flutter / Dart | instalado nesta fase: Flutter 3.50.1 (Dart 3.14) |
| JDK 17 + Android SDK | ficam para a Fase 10 (geração do APK) |
| Supabase CLI / Docker | não instalados — não são necessários (usamos o Supabase em nuvem) |

## 2. Arquitetura

```
┌──────────────────────────────┐        HTTPS (TLS)        ┌──────────────────────────────┐
│  App Flutter (Web + Android) │ ───────────────────────▶ │ Supabase (plano gratuito)     │
│                              │                           │  • Auth (e-mail + senha)      │
│  features/  telas e forms    │  supabase_flutter         │  • PostgREST (API automática) │
│  domain/    regras puras     │  (chave pública + JWT)    │  • PostgreSQL + RLS           │
│  data/      repositórios     │ ◀───────────────────────  │  • Realtime (sincronização)   │
└──────────────────────────────┘                           └──────────────────────────────┘
```

Camadas (dependência sempre de fora para dentro):

1. **domain/** — Dart puro, sem Flutter nem Supabase. Modelos imutáveis e serviços de cálculo
   (saldos, faturas, parcelas, recorrências, investimentos, patrimônio, orçamento). É aqui que
   ficam todas as regras financeiras, e é aqui que os testes automatizados atuam.
2. **data/** — repositórios que convertem JSON ⇄ modelos e conversam com o Supabase.
3. **features/** — telas, formulários e estado (Riverpod). Não fazem conta: chamam o domínio.
4. **core/** — dinheiro (`Money`), datas (fuso America/Sao_Paulo), tema, componentes visuais.

Bibliotecas principais: `supabase_flutter`, `flutter_riverpod` (estado), `go_router`
(rotas com proteção por login), `fl_chart` (gráficos), `intl` (pt-BR), `decimal`
(quantidades e preços de ativos), `pdf` (exportação em PDF) e `archive` (a planilha .xlsx é montada pelo próprio app; o CSV também — Fase 8),
`flutter_local_notifications` (lembretes no Android, Fase 5).

### Decisões importantes

- **Dinheiro em centavos inteiros.** Todo valor monetário é `bigint` em centavos no banco e
  `int` na classe `Money` no app. Nunca `double`. Divisão (parcelas) distribui os centavos
  restantes na primeira parcela; multiplicação (quantidade × preço) usa `Decimal` com
  arredondamento bancário (meio-para-par).
- **Livro-razão único.** Todo fato financeiro é uma linha em `transactions`, com um `kind`:

  | kind | Efeito na conta | Conta como receita/despesa? |
  |---|---|---|
  | `income` | + conta de destino | receita |
  | `expense` (em conta) | − conta usada | despesa |
  | `expense` (no cartão) | nenhum (gera dívida no cartão) | despesa, no mês da fatura |
  | `transfer` | − origem, + destino | não |
  | `card_payment` | − conta pagadora; quita a fatura | **não** (liquidação da dívida) |
  | `invest_contribution` | − conta (opcional) | não (troca de ativo) |
  | `invest_redemption` | + conta (opcional) | não |
  | `invest_yield` | + conta (opcional) | receita (rendimento) |

  Assim a compra no cartão é despesa uma única vez, e o pagamento da fatura só reduz o saldo
  bancário e a dívida do cartão — nunca é despesa de novo.
- **Competência.** Cada lançamento tem `competence_on` (coluna gerada no banco):
  data da fatura para compras no cartão; vencimento para contas a pagar; senão a data do fato.
  Relatórios mensais e orçamento usam a competência; o fluxo de caixa usa `paid_on`.
- **Cartões.** Compra feita **no dia do fechamento ou depois** entra na fatura seguinte
  (regra da maioria dos bancos brasileiros); por isso o "melhor dia de compra" é o próprio dia
  do fechamento e é calculado, não digitado. Vencimento antes/igual ao fechamento cai no mês
  seguinte. Dias 29–31 são ajustados ao último dia de meses curtos.
  Limite utilizado = compras (inclusive parcelas futuras) − pagamentos.
- **Pendente × pago.** Contas a pagar/receber são lançamentos `pending` com vencimento.
  Saldos só consideram o que está `paid`.
- **Investimentos sem cotações inventadas.** O valor de mercado só existe quando você informa
  (`investment_valuations`). Sem avaliação, o app mostra o valor aplicado e sinaliza isso.
  Lucro = valor atual + resgates + rendimentos pagos em conta − aportes.
- **Patrimônio líquido** = saldos das contas + valor dos investimentos + bens − dívidas
  (dívida do cartão + financiamentos/empréstimos cadastrados). A evolução mensal é recalculada
  a partir do histórico, sem tabela de "fotografias".
- **Cálculo no app, dados no banco.** Por ser um único usuário (alguns milhares de lançamentos
  por ano), o app carrega o razão e calcula tudo no domínio testado. Medido na Fase 9 com
  ~10 mil lançamentos (5 anos de uso intenso): dashboard em ~0,1 s e cada relatório em até
  0,03 s, então não foi preciso levar cálculos para o banco (`test/domain/performance_test.dart`).

## 3. Banco de dados

Arquivo: `supabase/migrations/20261203000100_esquema_inicial.sql`.

| Tabela | Conteúdo |
|---|---|
| `settings` | preferências (alerta de orçamento %, dias de lembrete, tema) |
| `accounts` | contas: corrente, poupança, dinheiro, carteira digital, investimento |
| `credit_cards` | cartões: limite, dia de fechamento e vencimento, conta pagadora padrão |
| `categories` | categorias de receita/despesa (padrões + personalizadas) |
| `recurrences` | regras de lançamentos recorrentes (semanal … anual) |
| `transactions` | razão único (tabela acima), parcelas, recorrências, vencimentos |
| `investments` / `investment_valuations` | ativos e avaliações manuais de valor |
| `patrimony_items` / `patrimony_valuations` | bens (veículos, imóveis…) e dívidas, com histórico |
| `budgets` | orçamento do mês (total e por categoria) |
| `goals` / `goal_contributions` | metas, reserva de emergência, aportes nas metas |
| `private.app_owner` | quem é o proprietário (schema não exposto pela API) |

Integridade: chaves estrangeiras compostas `(id, user_id)` impedem que um lançamento aponte
para conta/categoria de outro usuário; `CHECK`s garantem as regras de cada `kind`
(ex.: pagamento de fatura exige cartão e conta; compra no cartão não tem conta bancária).

## 4. Segurança

- **Login individual** com e-mail e senha (Supabase Auth, senhas com hash bcrypt no servidor).
- **Sem cadastro público:** o app não tem tela de cadastro, o cadastro é desligado no painel do
  Supabase e um gatilho no banco recusa a criação de um segundo usuário.
- **RLS em todas as tabelas:** só o usuário autenticado **e** registrado como proprietário lê ou
  grava; o papel anônimo não tem nenhum privilégio nas tabelas.
- **Nada sensível no frontend:** o app só carrega a URL do projeto e a chave pública
  (publishable/anon), que é feita para ficar no cliente — a proteção vem da RLS. A chave
  secreta/service_role nunca entra no app nem no repositório. As duas vêm por `--dart-define`
  na hora do build, não ficam no código.
- **Rotas protegidas** no `go_router`: sem sessão, qualquer rota redireciona para o login.
- **Recuperação de senha** por e-mail do Supabase.
- **Validação** nos formulários e de novo no banco (`CHECK`, FKs, gatilho de categoria).
- **Comunicação** somente HTTPS/TLS.
- **Backup e restauração:** exportação completa em JSON pelo app e importação atômica
  (Configurações, Fase 9), além de `pg_dump`/`supabase db dump` documentado — o plano gratuito
  não inclui backups automáticos.
- O sistema **não guarda** senhas bancárias nem credenciais de instituições.

## 5. Organização de pastas

```
meu_financeiro/
├─ lib/
│  ├─ main.dart                 inicialização (pt-BR, fuso, Supabase)
│  ├─ app/                      MaterialApp, rotas, ambiente
│  ├─ core/                     money/, dates/, theme/, widgets/
│  ├─ domain/                   models/ e services/ (regras puras, testadas)
│  ├─ data/                     repositórios Supabase
│  └─ features/                 auth, dashboard, incomes, expenses, accounts, cards,
│                               bills, investments, patrimony, planning, reports, settings
├─ test/                        testes de domínio e de widgets
├─ supabase/migrations/         SQL versionado
├─ docs/                        arquitetura, setup do Supabase, publicação
└─ web/ android/                gerados pelo Flutter
```

## 6. Serviços externos e custos

| Serviço | Uso | Custo | Limitações do gratuito |
|---|---|---|---|
| Supabase Free | Auth, banco, API, realtime | R$ 0 | 500 MB de banco, 5 GB de tráfego/mês, **pausa após 1 semana sem uso** (reativa pelo painel), **sem backups automáticos** |
| Supabase Pro (opcional) | backups diários, sem pausa | US$ 25/mês | só se o gratuito incomodar |
| Cloudflare Pages | hospedar a versão Web | R$ 0 | 500 builds/mês, banda ilimitada |
| APK Android instalado direto no celular | uso pessoal | R$ 0 | sem Play Store |
| Google Play Console (opcional) | publicar na loja | US$ 25 uma vez | desnecessário para uso pessoal |
| E-mail do Supabase Auth | recuperação de senha | R$ 0 | poucos e-mails por hora; dá para plugar um SMTP gratuito se precisar |

Para uso pessoal diário, 500 MB comportam décadas de lançamentos. Os pontos de atenção do
plano gratuito (pausa e falta de backup automático) são cobertos pelo uso diário e pelo
backup em JSON do próprio app.

## 7. Cronograma por fases

| Fase | Entrega | Verificação antes de avançar |
|---|---|---|
| 1 | Arquitetura, estrutura do projeto, Flutter instalado | este documento + projeto compila |
| 2 | Esquema SQL, RLS, gatilhos, login, recuperação de senha | login real; teste de acesso negado sem login |
| 3 | Tema, navegação responsiva, dashboard | dashboard lendo dados reais |
| 4 | Receitas, despesas, contas, transferências, categorias | saldos conferidos com testes |
| 5 | Cartões, faturas, parcelas, contas a pagar/receber, recorrências, lembretes | testes de fatura/parcela |
| 6 | Investimentos e patrimônio | testes de preço médio, lucro e PL |
| 7 | Orçamento, metas, alertas | planejado × realizado testado |
| 8 | Relatórios + PDF, Excel e CSV | arquivos abertos e conferidos |
| 9 | Backup/restauração, testes gerais, desempenho | suíte completa verde |
| 10 | Publicação Web (Cloudflare Pages) e APK Android | app instalado no celular — feito como site na Tela de Início do iPhone; APK não gerado (ver `docs/PUBLICACAO.md`) |
