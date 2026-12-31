# ERD ? schema app hi?n c?

Ngu?n: `supabase/migrations/20261229073640_schema.sql`; c?c b?ng d??i ??y ???c ??nh ngh?a trong migration, kh?ng m? t? b?ng d? ki?n. C?c ???ng th? hi?n kh?a ngo?i; quan h? t?y ch?n v? duy nh?t d?a tr?n NOT NULL, PRIMARY KEY v? UNIQUE trong schema. `auth.users` thu?c Supabase Auth.

```mermaid
erDiagram
    profiles {
        uuid id PK,FK
        text full_name
        text phone
        text status
        timestamptz created_at
        timestamptz updated_at
    }
    staff_roles {
        uuid profile_id FK,PK
        text role PK
        uuid assigned_by FK
        timestamptz assigned_at
    }
    tables {
        uuid id PK
        text code
        text name
        text area
        int capacity
        text qr_token_hash
        text status
        boolean is_active
        timestamptz created_at
        timestamptz updated_at
    }
    table_sessions {
        uuid id PK
        uuid table_id FK
        uuid opened_by FK
        uuid closed_by FK
        integer guest_count
        text join_code_hash
        timestamptz join_expires_at
        text status
        timestamptz opened_at
        timestamptz checkout_at
        timestamptz paid_at
        timestamptz closed_at
        integer version
    }
    session_guests {
        uuid id PK
        uuid session_id FK
        text display_name
        text token_hash
        jsonb preferences
        text allergies
        timestamptz joined_at
        timestamptz expires_at
        timestamptz revoked_at
    }
    categories {
        uuid id PK
        text name
        text description
        text image_path
        int sort_order
        boolean is_active
        timestamptz created_at
        timestamptz updated_at
    }
    kitchen_stations {
        uuid id PK
        text name
        int capacity
        boolean is_active
        timestamptz created_at
    }
    menu_items {
        uuid id PK
        uuid category_id FK
        uuid station_id FK
        text code
        text name
        text description
        text image_path
        bigint base_price
        int prep_minutes
        text tags
        int sort_order
        boolean is_active
        boolean manual_closed
        timestamptz created_at
        timestamptz updated_at
    }
    option_groups {
        uuid id PK
        uuid menu_item_id FK
        text name
        int min_select
        int max_select
        int sort_order
        boolean is_active
    }
    options {
        uuid id PK
        uuid group_id FK
        text name
        bigint price_delta
        int sort_order
        boolean is_active
    }
    ingredients {
        uuid id PK
        text code
        text name
        text base_unit
        numeric on_hand
        numeric reserved_qty
        numeric avg_cost
        numeric reorder_point
        boolean is_active
        integer version
        timestamptz created_at
        timestamptz updated_at
    }
    ingredient_allergens {
        uuid ingredient_id FK,PK
        text allergen_code PK
    }
    unit_conversions {
        uuid id PK
        uuid ingredient_id FK
        text input_unit
        numeric multiplier
    }
    recipes {
        uuid id PK
        uuid menu_item_id FK
        integer version
        numeric yield_quantity
        boolean is_active
        uuid created_by FK
        timestamptz created_at
    }
    recipe_lines {
        uuid id PK
        uuid recipe_id FK
        uuid ingredient_id FK
        numeric quantity
    }
    option_recipe_deltas {
        uuid id PK
        uuid option_id FK
        uuid ingredient_id FK
        numeric quantity_delta
    }
    suppliers {
        uuid id PK
        text name
        text phone
        text email
        text address
        text note
        boolean is_active
        timestamptz created_at
    }
    purchase_receipts {
        uuid id PK
        text code
        uuid supplier_id FK
        uuid created_by FK
        bigint total_amount
        text status
        text note
        text request_key
        timestamptz received_at
        timestamptz created_at
    }
    purchase_lines {
        uuid id PK
        uuid receipt_id FK
        uuid ingredient_id FK
        numeric input_quantity
        text input_unit
        numeric conversion_factor
        numeric quantity_base
        numeric unit_price
        bigint line_total
    }
    orders {
        uuid id PK
        text order_code
        uuid session_id FK
        uuid guest_id FK
        uuid created_by FK
        text source
        text note
        text request_key
        timestamptz created_at
    }
    order_items {
        uuid id PK
        uuid order_id FK
        uuid menu_item_id FK
        uuid recipe_id FK
        uuid parent_item_id FK
        uuid station_id FK
        text name_snapshot
        integer quantity
        bigint base_price_snapshot
        bigint unit_price
        numeric cost_snapshot
        text note
        jsonb allergy_snapshot
        text status
        timestamptz accepted_at
        timestamptz started_at
        timestamptz ready_at
        timestamptz served_at
        integer version
        timestamptz created_at
    }
    order_item_options {
        uuid id PK
        uuid order_item_id FK
        uuid option_id FK
        text name_snapshot
        bigint price_delta_snapshot
        integer quantity
    }
    item_status_events {
        uuid id PK
        uuid order_item_id FK
        text from_status
        text to_status
        uuid actor_id FK
        jsonb detail
        timestamptz created_at
    }
    cancel_requests {
        uuid id PK
        uuid order_item_id FK
        uuid requested_by_guest FK
        uuid requested_by_staff FK
        int quantity
        text reason
        text status
        bigint fee_amount
        uuid decided_by FK
        text decision_note
        text request_key
        timestamptz requested_at
        timestamptz decided_at
    }
    service_requests {
        uuid id PK
        uuid session_id FK
        uuid guest_id FK
        uuid order_item_id FK
        text request_type
        text message
        text status
        uuid assigned_to FK
        text request_key
        timestamptz created_at
        timestamptz claimed_at
        timestamptz completed_at
    }
    stock_reservations {
        uuid id PK
        uuid order_item_id FK
        uuid ingredient_id FK
        numeric quantity
        numeric unit_cost_at_reserve
        text status
        timestamptz expires_at
        timestamptz consumed_at
        timestamptz released_at
        timestamptz created_at
    }
    stock_movements {
        uuid id PK
        uuid ingredient_id FK
        uuid purchase_line_id FK
        uuid order_item_id FK
        text movement_type
        numeric quantity_delta
        numeric unit_cost
        text reason
        uuid created_by FK
        text request_key
        timestamptz created_at
    }
    invoices {
        uuid id PK
        text invoice_code
        uuid session_id FK
        integer version
        bigint subtotal
        bigint discount_amount
        bigint additional_fee
        bigint total_amount
        text status
        timestamptz created_at
        timestamptz paid_at
        timestamptz voided_at
    }
    invoice_lines {
        uuid id PK
        uuid invoice_id FK
        uuid order_item_id FK
        text line_type
        text description
        integer quantity
        bigint unit_price
        bigint amount
        numeric cost_amount
        jsonb snapshot
    }
    payment_requests {
        uuid id PK
        uuid invoice_id FK
        text payment_code
        text method
        bigint amount
        text status
        bigint provider_order_code
        text provider_link_id
        text checkout_url
        text qr_code
        text request_key
        timestamptz created_at
        timestamptz expires_at
    }
    payment_events {
        uuid id PK
        text provider
        text external_transaction_id
        text reference
        bigint amount
        boolean verified
        text status
        jsonb payload_redacted
        timestamptz received_at
    }
    cash_shifts {
        uuid id PK
        uuid cashier_id FK
        bigint opening_cash
        bigint expected_cash
        bigint actual_cash
        text status
        text note
        timestamptz opened_at
        timestamptz closed_at
    }
    payments {
        uuid id PK
        uuid invoice_id FK
        uuid payment_request_id FK
        uuid payment_event_id FK
        uuid cash_shift_id FK
        uuid cashier_id FK
        text method
        text transaction_type
        bigint amount
        bigint received_amount
        bigint change_amount
        uuid original_payment_id FK
        text request_key
        timestamptz paid_at
    }
    expenses {
        uuid id PK
        text category
        text name
        bigint amount
        text description
        text attachment_path
        timestamptz incurred_at
        uuid created_by FK
        boolean is_active
        timestamptz created_at
    }
    settings {
        text key PK
        jsonb value
        text description
        uuid updated_by FK
        timestamptz updated_at
    }
    notifications {
        uuid id PK
        uuid recipient_id FK
        text title
        text message
        text notification_type
        uuid reference_id
        timestamptz read_at
        timestamptz created_at
    }
    audit_logs {
        uuid id PK
        uuid actor_id FK
        text action
        text entity_type
        uuid entity_id
        jsonb old_values
        jsonb new_values
        text request_id
        timestamptz created_at
    }
    outbox_events {
        uuid id PK
        text event_type
        uuid aggregate_id
        jsonb payload
        int attempts
        timestamptz next_retry_at
        timestamptz published_at
        timestamptz created_at
    }
    ai_threads {
        uuid id PK
        uuid guest_id FK
        timestamptz created_at
        timestamptz expires_at
        text status
    }
    ai_messages {
        uuid id PK
        uuid thread_id FK
        text role
        text content
        text request_key
        jsonb tool_facts
        timestamptz created_at
    }
    ai_threads ||--o{ ai_messages : references
    cash_shifts ||--o{ payments : references
    categories ||--o{ menu_items : references
    ingredients ||--o{ ingredient_allergens : references
    ingredients ||--o{ option_recipe_deltas : references
    ingredients ||--o{ purchase_lines : references
    ingredients ||--o{ recipe_lines : references
    ingredients ||--o{ stock_movements : references
    ingredients ||--o{ stock_reservations : references
    ingredients ||--o{ unit_conversions : references
    invoices ||--o{ invoice_lines : references
    invoices ||--o{ payment_requests : references
    invoices ||--o{ payments : references
    kitchen_stations ||--o{ menu_items : references
    kitchen_stations ||--o{ order_items : references
    menu_items ||--o{ option_groups : references
    menu_items ||--o{ order_items : references
    menu_items ||--o{ recipes : references
    option_groups ||--o{ options : references
    options ||--o{ option_recipe_deltas : references
    options ||--o{ order_item_options : references
    order_items ||--o{ cancel_requests : references
    order_items ||--o{ invoice_lines : references
    order_items ||--o{ item_status_events : references
    order_items ||--o{ order_item_options : references
    order_items ||--o{ order_items : references
    order_items ||--o{ service_requests : references
    order_items ||--o{ stock_movements : references
    order_items ||--o{ stock_reservations : references
    orders ||--o{ order_items : references
    payment_events ||--o{ payments : references
    payment_requests ||--o{ payments : references
    payments ||--o{ payments : references
    profiles ||--o{ audit_logs : references
    profiles ||--o{ cancel_requests : references
    profiles ||--o{ cash_shifts : references
    profiles ||--o{ expenses : references
    profiles ||--o{ item_status_events : references
    profiles ||--o{ notifications : references
    profiles ||--o{ orders : references
    profiles ||--o{ payments : references
    profiles ||--o{ purchase_receipts : references
    profiles ||--o{ recipes : references
    profiles ||--o{ service_requests : references
    profiles ||--o{ settings : references
    profiles ||--o{ staff_roles : references
    profiles ||--o{ stock_movements : references
    profiles ||--o{ table_sessions : references
    purchase_lines ||--o{ stock_movements : references
    purchase_receipts ||--o{ purchase_lines : references
    recipes ||--o{ order_items : references
    recipes ||--o{ recipe_lines : references
    session_guests ||--o{ ai_threads : references
    session_guests ||--o{ cancel_requests : references
    session_guests ||--o{ orders : references
    session_guests ||--o{ service_requests : references
    suppliers ||--o{ purchase_receipts : references
    table_sessions ||--o{ invoices : references
    table_sessions ||--o{ orders : references
    table_sessions ||--o{ service_requests : references
    table_sessions ||--o{ session_guests : references
    tables ||--o{ table_sessions : references
    ai_threads ||--o{ ai_messages : thread_id
    cash_shifts o|--o{ payments : cash_shift_id
    categories ||--o{ menu_items : category_id
    ingredients ||--o{ ingredient_allergens : ingredient_id
    ingredients ||--o{ option_recipe_deltas : ingredient_id
    ingredients ||--o{ purchase_lines : ingredient_id
    ingredients ||--o{ recipe_lines : ingredient_id
    ingredients ||--o{ stock_movements : ingredient_id
    ingredients ||--o{ stock_reservations : ingredient_id
    ingredients ||--o{ unit_conversions : ingredient_id
    invoices ||--o{ invoice_lines : invoice_id
    invoices ||--o{ payment_requests : invoice_id
    invoices ||--o{ payments : invoice_id
    kitchen_stations ||--o{ menu_items : station_id
    kitchen_stations ||--o{ order_items : station_id
    menu_items ||--o{ option_groups : menu_item_id
    menu_items ||--o{ order_items : menu_item_id
    menu_items ||--o{ recipes : menu_item_id
    option_groups ||--o{ options : group_id
    options ||--o{ option_recipe_deltas : option_id
    options ||--o{ order_item_options : option_id
    order_items o|--o{ invoice_lines : order_item_id
    order_items o|--o{ order_items : parent_item_id
    order_items o|--o{ service_requests : order_item_id
    order_items o|--o{ stock_movements : order_item_id
    order_items ||--o{ cancel_requests : order_item_id
    order_items ||--o{ item_status_events : order_item_id
    order_items ||--o{ order_item_options : order_item_id
    order_items ||--o{ stock_reservations : order_item_id
    orders ||--o{ order_items : order_id
    payment_events o|--o| payments : payment_event_id
    payment_requests ||--o{ payments : payment_request_id
    payment_requests ||--o{ payments : payment_request_id_invoice_id
    payments o|--o{ payments : original_payment_id
    profiles o|--o{ audit_logs : actor_id
    profiles o|--o{ cancel_requests : decided_by
    profiles o|--o{ cancel_requests : requested_by_staff
    profiles o|--o{ item_status_events : actor_id
    profiles o|--o{ orders : created_by
    profiles o|--o{ payments : cashier_id
    profiles o|--o{ recipes : created_by
    profiles o|--o{ service_requests : assigned_to
    profiles o|--o{ settings : updated_by
    profiles o|--o{ staff_roles : assigned_by
    profiles o|--o{ stock_movements : created_by
    profiles o|--o{ table_sessions : closed_by
    profiles ||--o{ cash_shifts : cashier_id
    profiles ||--o{ expenses : created_by
    profiles ||--o{ notifications : recipient_id
    profiles ||--o{ purchase_receipts : created_by
    profiles ||--o{ staff_roles : profile_id
    profiles ||--o{ table_sessions : opened_by
    purchase_lines o|--o{ stock_movements : purchase_line_id
    purchase_lines o|--o{ stock_movements : purchase_line_id_ingredient_id
    purchase_receipts ||--o{ purchase_lines : receipt_id
    recipes ||--o{ order_items : recipe_id
    recipes ||--o{ order_items : recipe_id_menu_item_id
    recipes ||--o{ recipe_lines : recipe_id
    session_guests o|--o{ cancel_requests : requested_by_guest
    session_guests o|--o{ orders : guest_id
    session_guests o|--o{ orders : guest_id_session_id
    session_guests o|--o{ service_requests : guest_id
    session_guests o|--o{ service_requests : guest_id_session_id
    session_guests ||--o{ ai_threads : guest_id
    suppliers o|--o{ purchase_receipts : supplier_id
    table_sessions ||--o{ invoices : session_id
    table_sessions ||--o{ orders : session_id
    table_sessions ||--o{ service_requests : session_id
    table_sessions ||--o{ session_guests : session_id
    tables ||--o{ table_sessions : table_id
    users ||--o| profiles : id
```

C?c c?m: `profiles`, `staff_roles` (t?i kho?n/quy?n); `tables`, `table_sessions`, `session_guests` (b?n/phi?n); `categories`, `menu_items`, `orders`, `order_items` (menu/order); `kitchen_stations`, `service_requests` (b?p/h? tr?); `ingredients`, `recipes`, `stock_movements` (kho); `invoices`, `payments` (thanh to?n); `expenses`, `ai_threads`, `ai_messages` (b?o c?o/AI).

C?c ???ng ???c g?n nh?n b?ng c?t kh?a ngo?i. Nh?ng r?ng bu?c c? ?i?u ki?n, index m?t ph?n, trigger v? CHECK b? sung ph?i ??i chi?u tr?c ti?p migration.
