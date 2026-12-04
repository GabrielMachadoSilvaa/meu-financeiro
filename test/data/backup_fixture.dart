/// Backup de exemplo (valores sintéticos) no formato que `public.export_backup`
/// devolve. Cada chamada devolve uma cópia nova, que o teste pode alterar.
Map<String, dynamic> sampleBackup() => {
      'formato': 'meu-financeiro-backup',
      'versao': 1,
      'aplicativo': 'Meu Financeiro',
      'gerado_em': '2026-12-03T17:30:00Z',
      'tabelas': <String, dynamic>{
        'settings': <String, dynamic>{
          'display_name': null,
          'budget_alert_percent': 80,
          'bill_reminder_days': 3,
          'theme_mode': 'system',
        },
        'categories': [
          <String, dynamic>{'id': 'cat-ali', 'kind': 'expense', 'name': 'Alimentação', 'is_archived': false, 'sort_order': 0},
          <String, dynamic>{'id': 'cat-sal', 'kind': 'income', 'name': 'Salário', 'is_archived': false, 'sort_order': 0},
        ],
        'accounts': [
          <String, dynamic>{
            'id': 'acc-a',
            'name': 'Conta A',
            'type': 'checking',
            'initial_balance_cents': 100000,
            'initial_balance_on': '2026-01-01',
            'include_in_totals': true,
            'is_archived': false,
            'sort_order': 0,
          },
        ],
        'credit_cards': [
          <String, dynamic>{
            'id': 'card-1',
            'name': 'Cartão',
            'limit_cents': 500000,
            'closing_day': 25,
            'due_day': 5,
            'payment_account_id': 'acc-a',
            'is_archived': false,
          },
        ],
        'investments': <dynamic>[],
        'investment_valuations': <dynamic>[],
        'patrimony_items': <dynamic>[],
        'patrimony_valuations': <dynamic>[],
        'recurrences': <dynamic>[],
        'transactions': [
          <String, dynamic>{
            'id': 'tx-1',
            'kind': 'expense',
            'status': 'paid',
            'description': 'Mercado',
            'amount_cents': 30000,
            'occurred_on': '2026-12-02',
            'paid_on': '2026-12-02',
            'account_id': 'acc-a',
            'category_id': 'cat-ali',
            'quantity': null,
          },
          <String, dynamic>{
            'id': 'tx-2',
            'kind': 'income',
            'status': 'pending',
            'description': 'Salário',
            'amount_cents': 500000,
            'occurred_on': '2026-12-05',
            'due_on': '2026-12-05',
            'account_id': 'acc-a',
            'category_id': 'cat-sal',
            'quantity': null,
          },
        ],
        'budgets': [
          <String, dynamic>{'id': 'b-1', 'month': '2026-12-01', 'category_id': 'cat-ali', 'limit_cents': 100000},
        ],
        'goals': [
          <String, dynamic>{'id': 'g-1', 'kind': 'saving', 'name': 'Viagem', 'target_cents': 1000000, 'is_archived': false},
        ],
        'goal_contributions': [
          <String, dynamic>{'id': 'gc-1', 'goal_id': 'g-1', 'contributed_on': '2026-11-10', 'amount_cents': 250000},
        ],
      },
    };
