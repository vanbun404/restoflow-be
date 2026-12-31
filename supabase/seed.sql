BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;

DO $$
DECLARE
    missing_emails text;
BEGIN
    SELECT string_agg(expected.email, ', ' ORDER BY expected.email)
    INTO missing_emails
    FROM (VALUES
        ('owner@seed.restoflow.test'),
        ('waiter@seed.restoflow.test'),
        ('kitchen@seed.restoflow.test'),
        ('cashier@seed.restoflow.test'),
        ('inactive@seed.restoflow.test')
    ) AS expected(email)
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.users u WHERE lower(u.email) = expected.email
    );

    IF missing_emails IS NOT NULL THEN
        RAISE EXCEPTION 'Create test users in Supabase Auth before seeding: %', missing_emails;
    END IF;

    IF EXISTS (
        SELECT 1 FROM auth.users u
        JOIN app.profiles p ON p.id = u.id
        WHERE lower(u.email) IN (
            'owner@seed.restoflow.test', 'waiter@seed.restoflow.test',
            'kitchen@seed.restoflow.test', 'cashier@seed.restoflow.test',
            'inactive@seed.restoflow.test'
        ) AND p.status <> CASE WHEN lower(u.email) = 'inactive@seed.restoflow.test'
                              THEN 'inactive' ELSE 'active' END
    ) THEN
        RAISE EXCEPTION 'An existing seed profile has an unexpected status; review it before seeding';
    END IF;
END $$;

INSERT INTO app.profiles (id, full_name, status)
SELECT u.id, seed.full_name, seed.status
FROM (VALUES
    ('owner@seed.restoflow.test', 'Owner Test', 'active'),
    ('waiter@seed.restoflow.test', 'Waiter Test', 'active'),
    ('kitchen@seed.restoflow.test', 'Kitchen Test', 'active'),
    ('cashier@seed.restoflow.test', 'Cashier Test', 'active'),
    ('inactive@seed.restoflow.test', 'Inactive Test', 'inactive')
) AS seed(email, full_name, status)
JOIN auth.users u ON lower(u.email) = seed.email
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.staff_roles (profile_id, role)
SELECT u.id, seed.role
FROM (VALUES
    ('owner@seed.restoflow.test', 'owner'),
    ('waiter@seed.restoflow.test', 'waiter'),
    ('kitchen@seed.restoflow.test', 'kitchen'),
    ('cashier@seed.restoflow.test', 'cashier'),
    ('inactive@seed.restoflow.test', 'waiter')
) AS seed(email, role)
JOIN auth.users u ON lower(u.email) = seed.email
ON CONFLICT (profile_id, role) DO NOTHING;

-- Fixed IDs make repeated runs non-duplicating. Random hashes below are inert
-- placeholders: they do not correspond to usable QR, join, or guest tokens.
INSERT INTO app.tables (id, code, name, area, capacity, qr_token_hash)
SELECT v.id::uuid, v.code, v.name, v.area, v.capacity,
       replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '')
FROM (VALUES
    ('10000000-0000-4000-8000-000000000001', 'SEED-T01', 'Bàn mẫu 01', 'Khu mẫu', 4),
    ('10000000-0000-4000-8000-000000000002', 'SEED-T02', 'Bàn mẫu 02', 'Khu mẫu', 4)
) AS v(id, code, name, area, capacity)
WHERE NOT EXISTS (SELECT 1 FROM app.tables t WHERE t.id = v.id::uuid);

INSERT INTO app.table_sessions (id, table_id, opened_by, guest_count, join_code_hash, join_expires_at)
SELECT v.id::uuid, v.table_id::uuid, u.id, 2,
       replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
       now() + interval '30 days'
FROM (VALUES
    ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001'),
    ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000002')
) AS v(id, table_id)
JOIN auth.users u ON lower(u.email) = 'waiter@seed.restoflow.test'
WHERE NOT EXISTS (SELECT 1 FROM app.table_sessions s WHERE s.id = v.id::uuid);

UPDATE app.tables
SET status = 'occupied'
WHERE id IN ('10000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000002')
  AND status = 'available'
  AND EXISTS (SELECT 1 FROM app.table_sessions s WHERE s.table_id = app.tables.id AND s.status = 'active');

INSERT INTO app.session_guests (id, session_id, display_name, token_hash, expires_at)
SELECT v.id::uuid, v.session_id::uuid, v.display_name,
       replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
       now() + interval '30 days'
FROM (VALUES
    ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'Khách mẫu A'),
    ('30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'Khách mẫu B')
) AS v(id, session_id, display_name)
WHERE NOT EXISTS (SELECT 1 FROM app.session_guests g WHERE g.id = v.id::uuid);

INSERT INTO app.categories (id, name, description, sort_order)
VALUES
    ('40000000-0000-4000-8000-000000000001', 'Món chính mẫu', 'Danh mục dùng cho kiểm thử', 1),
    ('40000000-0000-4000-8000-000000000002', 'Đồ uống mẫu', 'Danh mục dùng cho kiểm thử', 2)
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.kitchen_stations (id, name, capacity)
VALUES ('50000000-0000-4000-8000-000000000001', 'Bếp mẫu', 3)
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.menu_items (id, category_id, station_id, code, name, base_price, prep_minutes, sort_order)
VALUES
    ('60000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'SEED-M01', 'Cơm gà mẫu', 65000, 20, 1),
    ('60000000-0000-4000-8000-000000000002', '40000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000001', 'SEED-M02', 'Trà chanh mẫu', 25000, 5, 2)
ON CONFLICT (id) DO NOTHING;


INSERT INTO app.ingredients (id, code, name, base_unit, on_hand, avg_cost, reorder_point)
VALUES
    ('70000000-0000-4000-8000-000000000001', 'SEED-I01', 'Gạo mẫu', 'kg', 20, 20000, 3),
    ('70000000-0000-4000-8000-000000000002', 'SEED-I02', 'Thịt gà mẫu', 'kg', 15, 90000, 2),
    ('70000000-0000-4000-8000-000000000003', 'SEED-I03', 'Trà mẫu', 'g', 1000, 100, 100)
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.stock_movements (id, ingredient_id, movement_type, quantity_delta, unit_cost, reason, created_by, request_key)
SELECT v.id::uuid, v.ingredient_id::uuid, 'opening', v.quantity, v.unit_cost,
       'Tồn đầu kỳ dùng cho kiểm thử', u.id, v.request_key
FROM (VALUES
    ('71000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 20::numeric, 20000::numeric, 'seed-opening-rice'),
    ('71000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000002', 15::numeric, 90000::numeric, 'seed-opening-chicken'),
    ('71000000-0000-4000-8000-000000000003', '70000000-0000-4000-8000-000000000003', 1000::numeric, 100::numeric, 'seed-opening-tea')
) AS v(id, ingredient_id, quantity, unit_cost, request_key)
JOIN auth.users u ON lower(u.email) = 'owner@seed.restoflow.test'
WHERE NOT EXISTS (SELECT 1 FROM app.stock_movements m WHERE m.id = v.id::uuid);

INSERT INTO app.recipes (id, menu_item_id, created_by)
SELECT v.id::uuid, v.menu_item_id::uuid, u.id
FROM (VALUES
    ('80000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000001'),
    ('80000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000002')
) AS v(id, menu_item_id)
JOIN auth.users u ON lower(u.email) = 'owner@seed.restoflow.test'
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.recipe_lines (id, recipe_id, ingredient_id, quantity)
VALUES
    ('81000000-0000-4000-8000-000000000001', '80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000001', 0.2),
    ('81000000-0000-4000-8000-000000000002', '80000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000002', 0.15),
    ('81000000-0000-4000-8000-000000000003', '80000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000003', 5)
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.orders (id, order_code, session_id, guest_id, source, request_key)
VALUES
    ('90000000-0000-4000-8000-000000000001', 'SEED-O01', '20000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 'customer', 'seed-order-01'),
    ('90000000-0000-4000-8000-000000000002', 'SEED-O02', '20000000-0000-4000-8000-000000000002', '30000000-0000-4000-8000-000000000002', 'customer', 'seed-order-02')
ON CONFLICT (id) DO NOTHING;

INSERT INTO app.order_items (id, order_id, menu_item_id, recipe_id, station_id, name_snapshot, quantity, base_price_snapshot, unit_price)
VALUES
    ('91000000-0000-4000-8000-000000000001', '90000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000001', '80000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'Cơm gà mẫu', 1, 65000, 65000),
    ('91000000-0000-4000-8000-000000000002', '90000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000002', '80000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000001', 'Trà chanh mẫu', 1, 25000, 25000)
ON CONFLICT (id) DO NOTHING;

COMMIT;
