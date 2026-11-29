-- Additive migration. Rollback: deploy the previous app, keep these tables/nullable
-- columns; removing them would discard wallet/recurrence history.
CREATE TABLE wallets (
 id UUID PRIMARY KEY,
 user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 name VARCHAR(60) NOT NULL,
 type VARCHAR(10) NOT NULL CHECK(type IN ('cash','bank','other')),
 opening_balance NUMERIC(15,0) NOT NULL DEFAULT 0 CHECK(abs(opening_balance)<=1000000000000),
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 UNIQUE(id,user_id)
);
CREATE UNIQUE INDEX wallets_name_idx ON wallets(user_id,lower(name));
ALTER TABLE transactions ADD COLUMN wallet_id UUID;
ALTER TABLE transactions ADD CONSTRAINT transactions_wallet_owner_fk
 FOREIGN KEY(wallet_id,user_id) REFERENCES wallets(id,user_id) ON DELETE RESTRICT;
CREATE TABLE transfers (
 id UUID PRIMARY KEY,
 user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 from_wallet_id UUID NOT NULL,
 to_wallet_id UUID NOT NULL,
 amount NUMERIC(15,0) NOT NULL CHECK(amount>0 AND amount<=1000000000000),
 occurred_on DATE NOT NULL,
 note VARCHAR(500) NOT NULL DEFAULT '',
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 CHECK(from_wallet_id<>to_wallet_id),
 FOREIGN KEY(from_wallet_id,user_id) REFERENCES wallets(id,user_id) ON DELETE RESTRICT,
 FOREIGN KEY(to_wallet_id,user_id) REFERENCES wallets(id,user_id) ON DELETE RESTRICT
);
CREATE INDEX transfers_owner_date_idx ON transfers(user_id,occurred_on DESC);
CREATE TABLE recurring_transactions (
 id UUID PRIMARY KEY,
 user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 category_id UUID NOT NULL,
 wallet_id UUID,
 kind VARCHAR(7) NOT NULL CHECK(kind IN ('income','expense')),
 amount NUMERIC(15,0) NOT NULL CHECK(amount>0 AND amount<=1000000000000),
 note VARCHAR(500) NOT NULL DEFAULT '',
 payment_method VARCHAR(10) NOT NULL DEFAULT 'cash' CHECK(payment_method IN ('cash','bank','other')),
 frequency VARCHAR(10) NOT NULL CHECK(frequency IN ('daily','weekly','monthly')),
 next_on DATE NOT NULL,
 anchor_day INTEGER NOT NULL CHECK(anchor_day BETWEEN 1 AND 31),
 end_on DATE,
 enabled BOOLEAN NOT NULL DEFAULT true,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 FOREIGN KEY(category_id,user_id,kind) REFERENCES categories(id,user_id,kind) ON DELETE RESTRICT,
 FOREIGN KEY(wallet_id,user_id) REFERENCES wallets(id,user_id) ON DELETE RESTRICT
);
CREATE INDEX recurring_due_idx ON recurring_transactions(enabled,next_on);
CREATE TABLE recurring_occurrences (
 recurring_id UUID NOT NULL REFERENCES recurring_transactions(id) ON DELETE CASCADE,
 scheduled_on DATE NOT NULL,
 transaction_id UUID REFERENCES transactions(id) ON DELETE SET NULL,
 PRIMARY KEY(recurring_id,scheduled_on)
);
