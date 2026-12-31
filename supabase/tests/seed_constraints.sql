-- Run only on a test database after migrations and seed.sql.
-- Each negative test is rolled back inside its exception block; the outer
-- transaction also rolls back. A missing seed row causes a failure, not PASS.
BEGIN;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;

DO $$
DECLARE
    session_a uuid := '20000000-0000-4000-8000-000000000001';
    guest_a uuid := '30000000-0000-4000-8000-000000000001';
    item_b uuid := '91000000-0000-4000-8000-000000000002';
    actual_message text;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM app.session_guests WHERE id = guest_a AND session_id = session_a)
       OR NOT EXISTS (SELECT 1 FROM app.order_items WHERE id = item_b) THEN
        RAISE EXCEPTION 'Missing seed data: run seed.sql first';
    END IF;

    BEGIN
        INSERT INTO app.service_requests (session_id, guest_id, order_item_id, request_type, request_key)
        VALUES (session_a, guest_a, item_b, 'hurry', 'seed-test-cross-session');
        RAISE EXCEPTION 'FAIL: cross-session item was accepted';
    EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
        IF actual_message <> 'SERVICE_ITEM_SCOPE' THEN RAISE; END IF;
        RAISE NOTICE 'PASS: cross-session item rejected';
    END;

    BEGIN
        INSERT INTO app.service_requests (session_id, request_type, request_key)
        VALUES ('ffffffff-ffff-4fff-8fff-ffffffffffff', 'call_staff', 'seed-test-invalid-fk');
        RAISE EXCEPTION 'FAIL: invalid foreign key was accepted';
    EXCEPTION WHEN foreign_key_violation THEN
        RAISE NOTICE 'PASS: invalid foreign key rejected';
    END;

    BEGIN
        INSERT INTO app.menu_items (category_id, station_id, code, name, base_price)
        VALUES ('40000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001', 'seed-test-invalid-price', 'Invalid', -1);
        RAISE EXCEPTION 'FAIL: negative price was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS: negative price rejected';
    END;

    BEGIN
        INSERT INTO app.orders (order_code, session_id, guest_id, source, request_key)
        VALUES ('SEED-O01', session_a, guest_a, 'customer', 'seed-test-duplicate-code');
        RAISE EXCEPTION 'FAIL: duplicate order code was accepted';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'PASS: duplicate order code rejected';
    END;

    INSERT INTO app.service_requests (session_id, guest_id, request_type, request_key)
    VALUES (session_a, guest_a, 'call_staff', 'seed-test-valid-request');
    RAISE NOTICE 'PASS: valid service request accepted';
END $$;

ROLLBACK;
