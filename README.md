# Meu Financeiro

Sistema de **gestão financeira pessoal**, de um único proprietário, feito em **Flutter** (Web,
pronto para instalar na Tela de Início do iPhone ou do Android) com **Supabase** (PostgreSQL com
Row Level Security). Em português do Brasil, com Real (R$), datas DD/MM/AAAA e fuso
America/Sao_Paulo.

O projeto é aberto: pode copiar, estudar e usar para controlar as suas finanças (licença
[MIT](LICENSE)). Cada pessoa usa o **próprio** projeto Supabase gratuito; nenhum dado é
compartilhado.

## O que faz

- **Dashboard:** saldo disponível, receitas e despesas do mês, patrimônio líquido, faturas de
  cartão, contas a vencer, metas e gráficos (12 meses).
- **Receitas e despesas:** categorias padrão e personalizadas, parcelamento, recorrências
  (semanal a anual), contas a pagar e a receber.
- **Contas bancárias e transferências** (transferência não conta como receita nem despesa).
- **Cartões de crédito:** fechamento e vencimento, faturas, compras parceladas, limite; a compra é
  a despesa e o pagamento da fatura só quita a dívida.
- **Investimentos:** aportes, resgates, rendimentos e valor de mercado informado por você (nenhuma
  cotação é inventada).
- **Patrimônio:** bens e dívidas; patrimônio líquido = ativos − passivos.
- **Planejamento:** limite do mês (total e por categoria), metas, reserva de emergência e alertas.
- **Relatórios** (9, com filtro de período) e exportação em **PDF, Excel e CSV**.
- **Backup e restauração** completos em JSON (restauração "tudo ou nada" no banco).
- **Segurança:** login individual, sem cadastro público, RLS em todas as tabelas, nenhuma chave
  secreta no app.

Dinheiro é guardado em **centavos inteiros** (nunca `double`) e todas as regras financeiras ficam
em `lib/domain`, cobertas por 200+ testes automáticos.

## Como usar este projeto

1. **Ferramentas:** [Flutter](https://docs.flutter.dev/get-started/install) 3.50 ou mais novo e
   Python 3 (para os scripts de `tool/`).
2. **Banco:** crie um projeto gratuito no [Supabase](https://supabase.com) e siga
   [docs/SETUP_SUPABASE.md](docs/SETUP_SUPABASE.md) (rodar as migrações de
   `supabase/migrations/` em ordem, desligar o cadastro público e criar o seu usuário — o
   primeiro usuário vira o proprietário e um gatilho recusa um segundo).
3. **Configuração local:** copie `env/dev.example.json` para `env/dev.json` e preencha o
   endereço do projeto e a chave **pública** (publishable). O app recusa chaves secretas.
4. **Rodar:**

   ```powershell
   flutter pub get
   flutter test
   flutter run -d chrome --web-port 5310 --dart-define-from-file=env/dev.json
   ```

5. **Publicar** (opcional, Cloudflare Pages gratuito): veja [docs/PUBLICACAO.md](docs/PUBLICACAO.md).

Arquitetura, modelo do banco, decisões e custos: [docs/ARQUITETURA.md](docs/ARQUITETURA.md).

## Comandos úteis

```powershell
flutter test                                     # testes
flutter analyze                                  # análise estática
flutter build web --release --no-web-resources-cdn --dart-define-from-file=env/dev.json
python tool/serve_web.py 5310                    # serve o build em http://127.0.0.1:5310
```

## Estrutura

```
lib/
  app/        inicialização, rotas protegidas, autenticação, ambiente
  core/       Money (centavos), datas, relógio de Brasília, tema, arquivos
  data/       acesso ao Supabase, exportações (PDF/Excel/CSV), backup
  domain/     modelos e regras financeiras puras (testadas)
  features/   telas por módulo
supabase/migrations/   esquema SQL com RLS e funções de backup
test/                  testes de regras, telas, exportações e desempenho
tool/                  servidor local do build e gerador de cabeçalhos de segurança
```

## Como foi feito

Desenvolvido em 10 fases, cada uma verificada antes da seguinte:

| Fase | Entrega |
|---|---|
| 1 | Arquitetura e estrutura |
| 2 | Banco, autenticação e segurança (RLS, sem cadastro público, proprietário único) |
| 3 | Interface responsiva e dashboard |
| 4 | Receitas, despesas, contas e transferências |
| 5 | Cartões, faturas, parcelas, contas a pagar e recorrências |
| 6 | Investimentos e patrimônio |
| 7 | Planejamento: orçamento, limites, metas e alertas |
| 8 | Relatórios e exportação em PDF, Excel e CSV |
| 9 | Backup e restauração, revisão geral, testes e desempenho |
| 10 | Publicação Web (Cloudflare Pages) e instalação na Tela de Início do iPhone |

Verificações de segurança da Fase 2: 13 tabelas com RLS e política só do proprietário; papel
anônimo sem nenhuma permissão (leitura sem login → HTTP 401); cadastro público recusado pela API
(`signup_disabled`); gatilho bloqueia um segundo usuário.

## Licença

[MIT](LICENSE). A fonte Inter, incluída em `assets/fonts`, é distribuída sob a
[SIL Open Font License](assets/fonts/OFL.txt).
