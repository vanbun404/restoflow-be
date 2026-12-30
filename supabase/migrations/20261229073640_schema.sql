BEGIN;
CREATE SCHEMA app;

CREATE TABLE app.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  full_name text not null check(length(trim(full_name))>0),
  phone text,
  status text not null default 'active' check(status in ('active','inactive')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

CREATE TABLE app.staff_roles (
  profile_id uuid not null references app.profiles(id) on delete restrict,
  role text not null check(role in ('owner','waiter','kitchen','cashier')),
  assigned_by uuid references app.profiles(id) on delete restrict,
  assigned_at timestamptz not null default now(),
  primary key(profile_id,role)
);

CREATE TABLE app.tables (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null check(length(trim(name))>0),
  area text,
  capacity int not null check(capacity>0),
  qr_token_hash text not null unique,
  status text not null default 'available' check(status in ('available','occupied')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

CREATE TABLE app.table_sessions (
  id uuid primary key default gen_random_uuid(),
  table_id uuid not null references app.tables(id) on delete restrict,
  opened_by uuid not null references app.profiles(id) on delete restrict,
  closed_by uuid references app.profiles(id) on delete restrict,
  guest_count integer not null check(guest_count>0),
  join_code_hash text not null,
  join_expires_at timestamptz not null,
  status text not null default 'active' check(status in ('active','checkout','review','closed')),
  opened_at timestamptz not null default now(),
  checkout_at timestamptz,
  paid_at timestamptz,
  closed_at timestamptz,
  version integer not null default 1 check(version>0),
  check(closed_at is null or closed_at>=opened_at)
);

CREATE TABLE app.session_guests (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references app.table_sessions(id) on delete restrict,
  display_name text,
  token_hash text not null unique,
  preferences jsonb not null default '{}' check(jsonb_typeof(preferences)='object'),
  allergies text[] not null default '{}',
  joined_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  unique(id,session_id),
  check(expires_at>joined_at)
);

CREATE TABLE app.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(trim(name))>0),
  description text,
  image_path text,
  sort_order int not null default 0 check(sort_order>=0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

CREATE TABLE app.kitchen_stations (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(trim(name))>0),
  capacity int not null default 1 check(capacity>0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

CREATE TABLE app.menu_items (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references app.categories(id) on delete restrict,
  station_id uuid not null references app.kitchen_stations(id) on delete restrict,
  code text not null unique,
  name text not null check(length(trim(name))>0),
  description text,
  image_path text,
  base_price bigint not null check(base_price>=0 and base_price<=9007199254740991),
  prep_minutes int check(prep_minutes>0),
  tags text[] not null default '{}',
  sort_order int not null default 0 check(sort_order>=0),
  is_active boolean not null default true,
  manual_closed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

CREATE TABLE app.option_groups (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references app.menu_items(id) on delete restrict,
  name text not null check(length(trim(name))>0),
  min_select int not null default 0,
  max_select int not null default 1,
  sort_order int not null default 0 check(sort_order>=0),
  is_active boolean not null default true,
  check(0<=min_select and min_select<=max_select)
);

CREATE TABLE app.options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references app.option_groups(id) on delete restrict,
  name text not null check(length(trim(name))>0),
  price_delta bigint not null default 0 check(price_delta>=0 and price_delta<=9007199254740991),
  sort_order int not null default 0 check(sort_order>=0),
  is_active boolean not null default true
);

CREATE TABLE app.ingredients (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null check(length(trim(name))>0),
  base_unit text not null check(length(trim(base_unit))>0),
  on_hand numeric(14,3) not null default 0 check(on_hand>=0),
  reserved_qty numeric(14,3) not null default 0 check(reserved_qty>=0),
  avg_cost numeric(18,6) not null default 0 check(avg_cost>=0),
  reorder_point numeric(14,3) not null default 0 check(reorder_point>=0),
  is_active boolean not null default true,
  version integer not null default 1 check(version>0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(reserved_qty<=on_hand)
);

CREATE TABLE app.ingredient_allergens (
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  allergen_code text not null check(length(trim(allergen_code))>0),
  primary key(ingredient_id,allergen_code)
);

CREATE TABLE app.unit_conversions (
  id uuid primary key default gen_random_uuid(),
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  input_unit text not null check(length(trim(input_unit))>0),
  multiplier numeric(14,6) not null check(multiplier>0),
  unique(ingredient_id,input_unit)
);

CREATE TABLE app.recipes (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references app.menu_items(id) on delete restrict,
  version integer not null default 1 check(version>0),
  yield_quantity numeric(14,3) not null default 1 check(yield_quantity>0),
  is_active boolean not null default true,
  created_by uuid references app.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  unique(menu_item_id,version),
  unique(id,menu_item_id)
);

CREATE TABLE app.recipe_lines (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references app.recipes(id) on delete restrict,
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  quantity numeric(14,3) not null check(quantity>0),
  unique(recipe_id,ingredient_id)
);

CREATE TABLE app.option_recipe_deltas (
  id uuid primary key default gen_random_uuid(),
  option_id uuid not null references app.options(id) on delete restrict,
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  quantity_delta numeric(14,3) not null check(quantity_delta<>0),
  unique(option_id,ingredient_id)
);

CREATE TABLE app.suppliers (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(trim(name))>0),
  phone text,
  email text,
  address text,
  note text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

CREATE TABLE app.purchase_receipts (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  supplier_id uuid references app.suppliers(id) on delete restrict,
  created_by uuid not null references app.profiles(id) on delete restrict,
  total_amount bigint not null default 0 check(total_amount>=0 and total_amount<=9007199254740991),
  status text not null default 'draft' check(status in ('draft','posted','void')),
  note text,
  request_key text not null unique,
  received_at timestamptz,
  created_at timestamptz not null default now(),
  check(status<>'posted' or received_at is not null)
);

CREATE TABLE app.purchase_lines (
  id uuid primary key default gen_random_uuid(),
  receipt_id uuid not null references app.purchase_receipts(id) on delete restrict,
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  input_quantity numeric(14,3) not null check(input_quantity>0),
  input_unit text not null check(length(trim(input_unit))>0),
  conversion_factor numeric(14,6) not null check(conversion_factor>0),
  quantity_base numeric(14,3) not null check(quantity_base>0),
  unit_price numeric(18,6) not null check(unit_price>=0),
  line_total bigint not null check(line_total>=0 and line_total<=9007199254740991),
  check(quantity_base=round(input_quantity*conversion_factor,3)),
  unique(id,ingredient_id)
);

CREATE TABLE app.orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique,
  session_id uuid not null references app.table_sessions(id) on delete restrict,
  guest_id uuid references app.session_guests(id) on delete restrict,
  created_by uuid references app.profiles(id) on delete restrict,
  source text not null check(source in ('customer','staff')),
  note text,
  request_key text not null,
  created_at timestamptz not null default now(),
  unique(session_id,request_key),
  foreign key(guest_id,session_id) references app.session_guests(id,session_id),
  check((source='customer' and guest_id is not null and created_by is null) or (source='staff' and created_by is not null)),
  unique(id,session_id)
);

CREATE TABLE app.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references app.orders(id) on delete restrict,
  menu_item_id uuid not null references app.menu_items(id) on delete restrict,
  recipe_id uuid not null references app.recipes(id) on delete restrict,
  parent_item_id uuid references app.order_items(id) on delete restrict,
  station_id uuid not null references app.kitchen_stations(id) on delete restrict,
  name_snapshot text not null check(length(trim(name_snapshot))>0),
  quantity integer not null check(quantity>0),
  base_price_snapshot bigint not null check(base_price_snapshot>=0 and base_price_snapshot<=9007199254740991),
  unit_price bigint not null check(unit_price>=0 and unit_price<=9007199254740991),
  cost_snapshot numeric(18,6) check(cost_snapshot>=0),
  note text,
  allergy_snapshot jsonb not null default '{}',
  status text not null default 'pending' check(status in ('pending','accepted','preparing','ready','served','cancelled')),
  accepted_at timestamptz,
  started_at timestamptz,
  ready_at timestamptz,
  served_at timestamptz,
  version integer not null default 1 check(version>0),
  created_at timestamptz not null default now(),
  foreign key(recipe_id,menu_item_id) references app.recipes(id,menu_item_id),
  check(parent_item_id is null or parent_item_id<>id)
);

CREATE TABLE app.order_item_options (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references app.order_items(id) on delete restrict,
  option_id uuid not null references app.options(id) on delete restrict,
  name_snapshot text not null check(length(trim(name_snapshot))>0),
  price_delta_snapshot bigint not null check(price_delta_snapshot>=0 and price_delta_snapshot<=9007199254740991),
  quantity integer not null default 1 check(quantity>0),
  unique(order_item_id,option_id)
);

CREATE TABLE app.item_status_events (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references app.order_items(id) on delete restrict,
  from_status text,
  to_status text not null check(to_status in ('pending','accepted','preparing','ready','served','cancelled')),
  actor_id uuid references app.profiles(id) on delete restrict,
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);

CREATE TABLE app.cancel_requests (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references app.order_items(id) on delete restrict,
  requested_by_guest uuid references app.session_guests(id) on delete restrict,
  requested_by_staff uuid references app.profiles(id) on delete restrict,
  quantity int not null check(quantity>0),
  reason text not null check(length(trim(reason))>0),
  status text not null default 'pending' check(status in ('pending','approved','rejected')),
  fee_amount bigint not null default 0 check(fee_amount>=0 and fee_amount<=9007199254740991),
  decided_by uuid references app.profiles(id) on delete restrict,
  decision_note text,
  request_key text not null unique,
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  check(num_nonnulls(requested_by_guest,requested_by_staff)=1),
  check(status='pending' or (decided_by is not null and decided_at is not null))
);

CREATE TABLE app.service_requests (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references app.table_sessions(id) on delete restrict,
  guest_id uuid references app.session_guests(id) on delete restrict,
  order_item_id uuid references app.order_items(id) on delete restrict,
  request_type text not null check(request_type in ('call_staff','hurry','consult','other','ai_handoff','stock_shortage')),
  message text,
  status text not null default 'new' check(status in ('new','claimed','in_progress','completed','cancelled')),
  assigned_to uuid references app.profiles(id) on delete restrict,
  request_key text not null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  completed_at timestamptz,
  unique(session_id,request_key),
  foreign key(guest_id,session_id) references app.session_guests(id,session_id)
);

CREATE TABLE app.stock_reservations (
  id uuid primary key default gen_random_uuid(),
  order_item_id uuid not null references app.order_items(id) on delete restrict,
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  quantity numeric(14,3) not null check(quantity>0),
  unit_cost_at_reserve numeric(18,6) not null check(unit_cost_at_reserve>=0),
  status text not null default 'held' check(status in ('held','consumed','released')),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  released_at timestamptz,
  created_at timestamptz not null default now(),
  unique(order_item_id,ingredient_id),
  check((status='held' and consumed_at is null and released_at is null) or (status='consumed' and consumed_at is not null and released_at is null) or (status='released' and released_at is not null and consumed_at is null))
);

CREATE TABLE app.stock_movements (
  id uuid primary key default gen_random_uuid(),
  ingredient_id uuid not null references app.ingredients(id) on delete restrict,
  purchase_line_id uuid references app.purchase_lines(id) on delete restrict,
  order_item_id uuid references app.order_items(id) on delete restrict,
  movement_type text not null check(movement_type in ('opening','purchase','consumption','adjustment','waste','return')),
  quantity_delta numeric(14,3) not null check(quantity_delta<>0),
  unit_cost numeric(18,6) not null check(unit_cost>=0),
  reason text,
  created_by uuid references app.profiles(id) on delete restrict,
  request_key text not null unique,
  created_at timestamptz not null default now(),
  foreign key(purchase_line_id,ingredient_id) references app.purchase_lines(id,ingredient_id),
  check((movement_type in ('opening','purchase','return') and quantity_delta>0) or (movement_type in ('consumption','waste') and quantity_delta<0) or movement_type='adjustment'),
  check(movement_type<>'purchase' or purchase_line_id is not null),
  check(movement_type<>'consumption' or order_item_id is not null)
);

CREATE TABLE app.invoices (
  id uuid primary key default gen_random_uuid(),
  invoice_code text not null unique,
  session_id uuid not null references app.table_sessions(id) on delete restrict,
  version integer not null default 1 check(version>0),
  subtotal bigint not null default 0 check(subtotal>=0 and subtotal<=9007199254740991),
  discount_amount bigint not null default 0 check(discount_amount>=0 and discount_amount<=9007199254740991),
  additional_fee bigint not null default 0 check(additional_fee>=0 and additional_fee<=9007199254740991),
  total_amount bigint not null check(total_amount>=0 and total_amount<=9007199254740991),
  status text not null default 'pending' check(status in ('pending','paid','void','review')),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  voided_at timestamptz,
  unique(session_id,version),
  check(total_amount=subtotal-discount_amount+additional_fee),
  check(status<>'paid' or paid_at is not null)
);

CREATE TABLE app.invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references app.invoices(id) on delete restrict,
  order_item_id uuid references app.order_items(id) on delete restrict,
  line_type text not null check(line_type in ('item','cancel_fee','discount','adjustment','surcharge')),
  description text not null check(length(trim(description))>0),
  quantity integer not null check(quantity>0),
  unit_price bigint not null,
  amount bigint not null,
  cost_amount numeric(18,6) not null default 0 check(cost_amount>=0),
  snapshot jsonb not null default '{}',
  check(amount=quantity*unit_price),
  check(line_type<>'item' or (order_item_id is not null and amount>=0))
);

CREATE TABLE app.payment_requests (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references app.invoices(id) on delete restrict,
  payment_code text not null unique,
  method text not null check(method in ('cash','payos','mock')),
  amount bigint not null check(amount>=0 and amount<=9007199254740991),
  status text not null default 'pending' check(status in ('pending','paid','void','expired','review')),
  provider_order_code bigint unique check(provider_order_code>0 and provider_order_code<=9007199254740991),
  provider_link_id text unique,
  checkout_url text,
  qr_code text,
  request_key text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  unique(id,invoice_id)
);

CREATE TABLE app.payment_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check(length(trim(provider))>0),
  external_transaction_id text not null check(length(trim(external_transaction_id))>0),
  reference text,
  amount bigint not null check(amount>=0 and amount<=9007199254740991),
  verified boolean not null default false,
  status text not null default 'received' check(status in ('received','processed','review','rejected')),
  payload_redacted jsonb not null default '{}',
  received_at timestamptz not null default now(),
  unique(provider,external_transaction_id)
);

CREATE TABLE app.cash_shifts (
  id uuid primary key default gen_random_uuid(),
  cashier_id uuid not null references app.profiles(id) on delete restrict,
  opening_cash bigint not null default 0 check(opening_cash>=0 and opening_cash<=9007199254740991),
  expected_cash bigint check(expected_cash>=0),
  actual_cash bigint check(actual_cash>=0),
  status text not null default 'open' check(status in ('open','closed')),
  note text,
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  check(status<>'closed' or (expected_cash is not null and actual_cash is not null and closed_at is not null))
);

CREATE TABLE app.payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references app.invoices(id) on delete restrict,
  payment_request_id uuid not null references app.payment_requests(id) on delete restrict,
  payment_event_id uuid references app.payment_events(id) on delete restrict,
  cash_shift_id uuid references app.cash_shifts(id) on delete restrict,
  cashier_id uuid references app.profiles(id) on delete restrict,
  method text not null check(method in ('cash','payos','mock')),
  transaction_type text not null default 'settlement' check(transaction_type in ('settlement','refund','adjustment')),
  amount bigint not null check(amount>=0 and amount<=9007199254740991),
  received_amount bigint check(received_amount>=0),
  change_amount bigint check(change_amount>=0),
  original_payment_id uuid references app.payments(id) on delete restrict,
  request_key text not null unique,
  paid_at timestamptz not null default now(),
  unique(payment_event_id),
  foreign key(payment_request_id,invoice_id) references app.payment_requests(id,invoice_id),
  check((method='cash' and cashier_id is not null and cash_shift_id is not null and payment_event_id is null) or (method in ('payos','mock') and payment_event_id is not null)),
  check(transaction_type='settlement' or original_payment_id is not null),
  check(method<>'cash' or transaction_type<>'settlement' or (received_amount is not null and change_amount is not null and received_amount=amount+change_amount))
);

CREATE TABLE app.expenses (
  id uuid primary key default gen_random_uuid(),
  category text not null check(length(trim(category))>0),
  name text not null check(length(trim(name))>0),
  amount bigint not null check(amount>=0 and amount<=9007199254740991),
  description text,
  attachment_path text,
  incurred_at timestamptz not null,
  created_by uuid not null references app.profiles(id) on delete restrict,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

CREATE TABLE app.settings (
  key text primary key,
  value jsonb not null,
  description text,
  updated_by uuid references app.profiles(id) on delete restrict,
  updated_at timestamptz not null default now()
);

CREATE TABLE app.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references app.profiles(id) on delete restrict,
  title text not null check(length(trim(title))>0),
  message text not null check(length(trim(message))>0),
  notification_type text not null check(length(trim(notification_type))>0),
  reference_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

CREATE TABLE app.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references app.profiles(id) on delete restrict,
  action text not null check(length(trim(action))>0),
  entity_type text not null check(length(trim(entity_type))>0),
  entity_id uuid,
  old_values jsonb,
  new_values jsonb,
  request_id text,
  created_at timestamptz not null default now()
);

CREATE TABLE app.outbox_events (
  id uuid primary key default gen_random_uuid(),
  event_type text not null check(length(trim(event_type))>0),
  aggregate_id uuid not null,
  payload jsonb not null,
  attempts int not null default 0 check(attempts>=0),
  next_retry_at timestamptz not null default now(),
  published_at timestamptz,
  created_at timestamptz not null default now()
);

CREATE TABLE app.ai_threads (
  id uuid primary key default gen_random_uuid(),
  guest_id uuid not null references app.session_guests(id) on delete restrict,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  status text not null default 'active' check(status in ('active','closed'))
);

CREATE TABLE app.ai_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references app.ai_threads(id) on delete restrict,
  role text not null check(role in ('user','assistant')),
  content text not null check(length(trim(content))>0),
  request_key text not null,
  tool_facts jsonb not null default '{}',
  created_at timestamptz not null default now(),
  unique(thread_id,request_key,role)
);

COMMIT;
