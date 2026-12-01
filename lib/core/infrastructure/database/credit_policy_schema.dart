abstract final class CreditPolicySchema {
  static final statements = <String>[
    '''CREATE TABLE credit_policy_start (
      id INTEGER PRIMARY KEY CHECK(id=1), command_order INTEGER NOT NULL,
      starts_on TEXT NOT NULL CHECK(starts_on='2026-12-01'))''',
    '''INSERT INTO credit_policy_start SELECT 1,coalesce(max(rowid),0),'2026-12-01' FROM command_log''',
    '''CREATE TABLE credit_policy_baselines (
      debtor_id TEXT PRIMARY KEY REFERENCES debtors(id),
      balance_minor INTEGER NOT NULL CHECK(typeof(balance_minor)='integer' AND balance_minor>=0))''',
    '''INSERT INTO credit_policy_baselines
      SELECT d.id,coalesce(sum(b.remaining_minor),0) FROM debtors d
      LEFT JOIN debtor_receivables l ON l.debtor_id=d.id
      LEFT JOIN customer_receivable_balances b ON b.id=l.receivable_id GROUP BY d.id''',
    for (final table in ['credit_policy_start', 'credit_policy_baselines'])
      for (final action in ['INSERT', 'UPDATE', 'DELETE'])
        'CREATE TRIGGER ${table}_no_${action.toLowerCase()} BEFORE $action ON $table BEGIN SELECT RAISE(ABORT,\'Credit policy baseline is immutable\'); END',
  ];
}
