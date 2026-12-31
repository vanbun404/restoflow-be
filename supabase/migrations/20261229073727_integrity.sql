BEGIN;

CREATE UNIQUE INDEX uq_active_session ON app.table_sessions(table_id) WHERE status IN ('active','checkout','review');

CREATE UNIQUE INDEX uq_active_recipe ON app.recipes(menu_item_id) WHERE is_active;

CREATE UNIQUE INDEX uq_current_invoice ON app.invoices(session_id) WHERE status IN ('pending','review','paid');

CREATE UNIQUE INDEX uq_pending_payment_request ON app.payment_requests(invoice_id) WHERE status IN ('pending','review');

CREATE UNIQUE INDEX uq_settlement ON app.payments(invoice_id) WHERE transaction_type='settlement';

CREATE UNIQUE INDEX uq_open_shift ON app.cash_shifts(cashier_id) WHERE status='open';

CREATE INDEX ix_orders_session_date ON app.orders(session_id,created_at DESC);

CREATE INDEX ix_order_items_order ON app.order_items(order_id);

CREATE INDEX ix_kitchen_queue ON app.order_items(station_id,status,created_at);

CREATE INDEX ix_menu_category ON app.menu_items(category_id);

CREATE INDEX ix_options_group ON app.options(group_id);

CREATE INDEX ix_option_groups_menu ON app.option_groups(menu_item_id);

CREATE INDEX ix_recipe_ingredient ON app.recipe_lines(ingredient_id);

CREATE INDEX ix_stock_movement_ingredient ON app.stock_movements(ingredient_id,created_at DESC);

CREATE INDEX ix_stock_reservation_expiry ON app.stock_reservations(expires_at) WHERE status='held';

CREATE INDEX ix_service_queue ON app.service_requests(status,created_at);

CREATE INDEX ix_item_events ON app.item_status_events(order_item_id,created_at);

CREATE INDEX ix_purchase_lines_receipt ON app.purchase_lines(receipt_id);

CREATE INDEX ix_invoice_lines_invoice ON app.invoice_lines(invoice_id);

CREATE INDEX ix_payment_paid ON app.payments(paid_at);

CREATE INDEX ix_payment_shift ON app.payments(cash_shift_id);

CREATE INDEX ix_outbox_pending ON app.outbox_events(next_retry_at) WHERE published_at IS NULL;

CREATE INDEX ix_notification_recipient ON app.notifications(recipient_id,created_at DESC);

CREATE INDEX ix_ai_threads_guest ON app.ai_threads(guest_id);

CREATE INDEX ix_ai_messages_thread ON app.ai_messages(thread_id,created_at);

CREATE INDEX ix_guests_session ON app.session_guests(session_id);

CREATE INDEX ix_expenses_date ON app.expenses(incurred_at);

CREATE FUNCTION app.check_service_item_scope() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF NEW.order_item_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM app.order_items i JOIN app.orders o ON o.id=i.order_id WHERE i.id=NEW.order_item_id AND o.session_id=NEW.session_id) THEN
        RAISE EXCEPTION 'SERVICE_ITEM_SCOPE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER service_item_scope BEFORE INSERT OR UPDATE ON app.service_requests FOR EACH ROW EXECUTE FUNCTION app.check_service_item_scope();

CREATE FUNCTION app.check_selected_option() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM app.order_items i JOIN app.options o ON o.id=NEW.option_id JOIN app.option_groups g ON g.id=o.group_id WHERE i.id=NEW.order_item_id AND g.menu_item_id=i.menu_item_id) THEN
        RAISE EXCEPTION 'OPTION_SCOPE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER check_option_scope BEFORE INSERT OR UPDATE ON app.order_item_options FOR EACH ROW EXECUTE FUNCTION app.check_selected_option();

CREATE FUNCTION app.check_cancel_scope() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF NEW.requested_by_guest IS NOT NULL AND NOT EXISTS (SELECT 1 FROM app.order_items i JOIN app.orders o ON o.id=i.order_id JOIN app.session_guests g ON g.session_id=o.session_id WHERE i.id=NEW.order_item_id AND g.id=NEW.requested_by_guest) THEN
        RAISE EXCEPTION 'CANCEL_SCOPE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER check_cancel_scope BEFORE INSERT OR UPDATE ON app.cancel_requests FOR EACH ROW EXECUTE FUNCTION app.check_cancel_scope();

CREATE FUNCTION app.check_invoice_line_scope() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF NEW.order_item_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM app.order_items i JOIN app.orders o ON o.id=i.order_id JOIN app.invoices v ON v.session_id=o.session_id WHERE i.id=NEW.order_item_id AND v.id=NEW.invoice_id) THEN
        RAISE EXCEPTION 'INVOICE_ITEM_SCOPE' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER invoice_line_scope BEFORE INSERT OR UPDATE ON app.invoice_lines FOR EACH ROW EXECUTE FUNCTION app.check_invoice_line_scope();

CREATE FUNCTION app.touch_updated_at() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    NEW.updated_at=now();
    RETURN NEW;
END $$;

DO $$
DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['profiles','tables','categories','menu_items','ingredients','settings'] LOOP
        EXECUTE format('CREATE TRIGGER touch_updated_at BEFORE UPDATE ON app.%I FOR EACH ROW EXECUTE FUNCTION app.touch_updated_at()',t);
    END LOOP;
END $$;

CREATE FUNCTION app.check_item_transition() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    IF OLD.status <> NEW.status AND NOT ((OLD.status='pending' AND NEW.status IN ('accepted','cancelled')) OR (OLD.status='accepted' AND NEW.status IN ('preparing','cancelled')) OR (OLD.status='preparing' AND NEW.status IN ('ready','cancelled')) OR (OLD.status='ready' AND NEW.status IN ('served','cancelled'))) THEN
        RAISE EXCEPTION 'ITEM_STATE_CONFLICT' USING ERRCODE='23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER item_transition BEFORE UPDATE ON app.order_items FOR EACH ROW EXECUTE FUNCTION app.check_item_transition();

CREATE FUNCTION app.check_paid_invoice() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    IF OLD.status='paid' THEN
        RAISE EXCEPTION 'PAID_INVOICE_IMMUTABLE' USING ERRCODE='23514';
    END IF;
    IF TG_OP='DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER paid_invoice_immutable BEFORE UPDATE OR DELETE ON app.invoices FOR EACH ROW EXECUTE FUNCTION app.check_paid_invoice();

CREATE FUNCTION app.check_invoice_edit() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    s text;
    k uuid;
BEGIN
    IF TG_OP='DELETE' THEN
        k=OLD.invoice_id;
    ELSE
        k=NEW.invoice_id;
    END IF;
    IF TG_OP='UPDATE' AND OLD.invoice_id<>NEW.invoice_id THEN
        RAISE EXCEPTION 'INVOICE_LINE_REPARENT' USING ERRCODE='23514';
    END IF;
    SELECT status INTO s FROM app.invoices WHERE id=k FOR UPDATE;
    IF s IN ('paid','void') THEN
        RAISE EXCEPTION 'INVOICE_LINES_IMMUTABLE' USING ERRCODE='23514';
    END IF;
    IF TG_OP='DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER invoice_line_edit BEFORE INSERT OR UPDATE OR DELETE ON app.invoice_lines FOR EACH ROW EXECUTE FUNCTION app.check_invoice_edit();

CREATE VIEW app.v_inventory_summary WITH (security_invoker=true) AS SELECT id,code,name,base_unit,on_hand,reserved_qty,on_hand-reserved_qty AS available_qty,avg_cost,reorder_point,is_active FROM app.ingredients;

CREATE VIEW app.v_low_stock WITH (security_invoker=true) AS SELECT * FROM app.v_inventory_summary WHERE is_active AND available_qty<=reorder_point;

CREATE VIEW app.v_kitchen_queue WITH (security_invoker=true) AS SELECT i.id,i.station_id,i.order_id,o.session_id,i.name_snapshot,i.quantity,i.status,i.note,i.created_at FROM app.order_items i JOIN app.orders o ON o.id=i.order_id WHERE i.status IN ('pending','accepted','preparing','ready');

CREATE VIEW app.v_daily_revenue WITH (security_invoker=true) AS SELECT (paid_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS day, sum(CASE WHEN transaction_type='refund' THEN
-amount
ELSE
amount END) AS net_receipts FROM app.payments WHERE transaction_type IN ('settlement','refund') GROUP BY 1;

SET LOCAL lock_timeout = '10s';

LOCK TABLE app.tables, app.table_sessions, app.orders, app.order_items, app.order_item_options, app.ingredients, app.stock_reservations, app.stock_movements, app.invoices, app.invoice_lines, app.payment_requests, app.payment_events, app.cash_shifts, app.payments IN SHARE ROW EXCLUSIVE MODE;

ALTER TABLE app.payment_events ADD COLUMN payment_request_id uuid REFERENCES app.payment_requests(id) ON DELETE RESTRICT;

UPDATE app.payment_events e SET payment_request_id=p.payment_request_id FROM app.payments p WHERE p.payment_event_id=e.id;

CREATE INDEX ix_payment_events_request ON app.payment_events(payment_request_id);

CREATE INDEX ix_payments_refund_original ON app.payments(original_payment_id) WHERE transaction_type='refund';

CREATE INDEX ix_reservations_ingredient_held ON app.stock_reservations(ingredient_id) WHERE status='held';

ALTER TABLE app.payments ADD CONSTRAINT rf_payment_supported_type CHECK (transaction_type IN ('settlement','refund'));

ALTER TABLE app.payments ADD CONSTRAINT rf_payment_refund_positive CHECK (transaction_type<>'refund' OR amount>0);

ALTER TABLE app.invoice_lines ADD CONSTRAINT rf_invoice_line_sign CHECK ((line_type IN ('item','cancel_fee','surcharge') AND amount>=0) OR (line_type='discount' AND amount<=0));

ALTER TABLE app.cash_shifts ADD CONSTRAINT rf_shift_id_cashier_unique UNIQUE(id,cashier_id);

ALTER TABLE app.payments ADD CONSTRAINT rf_payment_shift_cashier_fk FOREIGN KEY(cash_shift_id,cashier_id) REFERENCES app.cash_shifts(id,cashier_id);

ALTER TABLE app.payments ADD CONSTRAINT rf_non_cash_no_shift CHECK(method='cash' OR (cash_shift_id IS NULL AND cashier_id IS NULL AND received_amount IS NULL AND change_amount IS NULL));

CREATE FUNCTION app.rf_fail(code text, obj uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    RAISE EXCEPTION USING ERRCODE='23514', MESSAGE=code, DETAIL=coalesce(obj::text,'unknown');
END $$;

CREATE FUNCTION app.rf_write_gate() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'RF_WRITE_REQUIRES_READ_COMMITTED' USING ERRCODE='0A000';
    END IF;
    PERFORM pg_advisory_xact_lock(729304,4001);
    RETURN NULL;
END $$;

CREATE FUNCTION app.rf_assert_invoice(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    i app.invoices%ROWTYPE;
    s numeric;
    d numeric;
    f numeric;
    paid_count bigint;
BEGIN
    SELECT * INTO i FROM app.invoices WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT coalesce(sum(amount) FILTER (WHERE line_type='item'),0), coalesce(-sum(amount) FILTER (WHERE line_type='discount'),0), coalesce(sum(amount) FILTER (WHERE line_type IN ('cancel_fee','surcharge')),0) INTO s,d,f FROM app.invoice_lines WHERE invoice_id=k;
    IF i.subtotal<>s OR i.discount_amount<>d OR i.additional_fee<>f OR i.total_amount<>s-d+f THEN
        PERFORM app.rf_fail('RF_INVOICE_TOTAL_MISMATCH',k);
    END IF;
    IF EXISTS(SELECT 1 FROM app.payment_requests r WHERE r.invoice_id=k AND r.amount<>i.total_amount) THEN
        PERFORM app.rf_fail('RF_REQUEST_AMOUNT_MISMATCH',k);
    END IF;
    SELECT count(*) INTO paid_count FROM app.payments WHERE invoice_id=k AND transaction_type='settlement';
    IF (i.status='paid' AND paid_count<>1) OR (i.status<>'paid' AND paid_count<>0) THEN
        PERFORM app.rf_fail('RF_INVOICE_SETTLEMENT_STATE',k);
    END IF;
    IF i.status='void' AND EXISTS(SELECT 1 FROM app.payment_requests WHERE invoice_id=k AND status IN ('pending','review','paid')) THEN
        PERFORM app.rf_fail('RF_VOID_INVOICE_HAS_ACTIVE_REQUEST',k);
    END IF;
    IF (i.status='paid' AND (i.paid_at IS NULL OR i.voided_at IS NOT NULL)) OR (i.status='void' AND (i.voided_at IS NULL OR i.paid_at IS NOT NULL)) OR (i.status IN ('pending','review') AND (i.paid_at IS NOT NULL OR i.voided_at IS NOT NULL)) THEN
        PERFORM app.rf_fail('RF_INVOICE_TIMESTAMP',k);
    END IF;
END $$;

CREATE FUNCTION app.rf_assert_request(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    r app.payment_requests%ROWTYPE;
    i app.invoices%ROWTYPE;
    n bigint;
BEGIN
    SELECT * INTO r FROM app.payment_requests WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT * INTO i FROM app.invoices WHERE id=r.invoice_id;
    IF r.amount<>i.total_amount THEN
        PERFORM app.rf_fail('RF_REQUEST_AMOUNT_MISMATCH',k);
    END IF;
    SELECT count(*) INTO n FROM app.payments WHERE payment_request_id=k AND transaction_type='settlement';
    IF (r.status='paid' AND (n<>1 OR i.status<>'paid')) OR (r.status<>'paid' AND n<>0) THEN
        PERFORM app.rf_fail('RF_REQUEST_SETTLEMENT_STATE',k);
    END IF;
    IF r.status IN ('pending','review') AND i.status NOT IN ('pending','review') THEN
        PERFORM app.rf_fail('RF_REQUEST_INVOICE_STATE',k);
    END IF;
END $$;

CREATE FUNCTION app.rf_assert_payment(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    p app.payments%ROWTYPE;
    r app.payment_requests%ROWTYPE;
    i app.invoices%ROWTYPE;
    e app.payment_events%ROWTYPE;
    sh app.cash_shifts%ROWTYPE;
    orig app.payments%ROWTYPE;
    total_refund numeric;
BEGIN
    SELECT * INTO p FROM app.payments WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT * INTO r FROM app.payment_requests WHERE id=p.payment_request_id;
    SELECT * INTO i FROM app.invoices WHERE id=p.invoice_id;
    IF r.invoice_id<>p.invoice_id OR r.method<>p.method OR r.amount<>i.total_amount OR r.status<>'paid' OR i.status<>'paid' THEN
        PERFORM app.rf_fail('RF_PAYMENT_REQUEST_MISMATCH',k);
    END IF;
    IF p.transaction_type='settlement' AND (p.amount<>r.amount OR p.original_payment_id IS NOT NULL) THEN
        PERFORM app.rf_fail('RF_PAYMENT_AMOUNT_MISMATCH',k);
    END IF;
    IF p.method='cash' THEN
        SELECT * INTO sh FROM app.cash_shifts WHERE id=p.cash_shift_id;
        IF NOT FOUND OR sh.cashier_id<>p.cashier_id OR p.paid_at<sh.opened_at OR (sh.closed_at IS NOT NULL AND p.paid_at>sh.closed_at) THEN
            PERFORM app.rf_fail('RF_PAYMENT_CASH_SHIFT_INVALID',k);
        END IF;
    ELSE
        SELECT * INTO e FROM app.payment_events WHERE id=p.payment_event_id;
        IF NOT FOUND OR NOT e.verified OR e.status<>'processed' OR e.provider<>p.method OR e.amount<>p.amount OR e.payment_request_id IS DISTINCT FROM p.payment_request_id THEN
            PERFORM app.rf_fail('RF_PAYMENT_EVENT_MISMATCH',k);
        END IF;
    END IF;
    IF p.transaction_type='refund' THEN
        SELECT * INTO orig FROM app.payments WHERE id=p.original_payment_id;
        IF NOT FOUND OR orig.transaction_type<>'settlement' OR orig.invoice_id<>p.invoice_id OR orig.payment_request_id<>p.payment_request_id OR orig.method<>p.method OR p.amount<=0 OR p.paid_at<orig.paid_at THEN
            PERFORM app.rf_fail('RF_REFUND_ORIGINAL_INVALID',k);
        END IF;
        SELECT coalesce(sum(amount),0) INTO total_refund FROM app.payments WHERE original_payment_id=orig.id AND transaction_type='refund';
        IF total_refund>orig.amount THEN
            PERFORM app.rf_fail('RF_REFUND_LIMIT',orig.id);
        END IF;
    END IF;
END $$;

CREATE FUNCTION app.rf_payment_insert() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    r app.payment_requests%ROWTYPE;
    i app.invoices%ROWTYPE;
    e app.payment_events%ROWTYPE;
    sh app.cash_shifts%ROWTYPE;
    orig app.payments%ROWTYPE;
    refunded numeric;
BEGIN
    SELECT * INTO i FROM app.invoices WHERE id=NEW.invoice_id FOR UPDATE;
    IF NOT FOUND THEN
        PERFORM app.rf_fail('RF_PAYMENT_INVOICE_INVALID',NEW.invoice_id);
    END IF;
    SELECT * INTO r FROM app.payment_requests WHERE id=NEW.payment_request_id FOR UPDATE;
    IF NOT FOUND OR r.invoice_id<>i.id OR r.method<>NEW.method OR r.amount<>i.total_amount THEN
        PERFORM app.rf_fail('RF_PAYMENT_REQUEST_MISMATCH',NEW.id);
    END IF;
    IF NEW.transaction_type='settlement' THEN
        IF i.status NOT IN ('pending','review') OR r.status NOT IN ('pending','review') OR (r.status='pending' AND r.expires_at IS NOT NULL AND r.expires_at<=clock_timestamp()) OR NEW.amount<>r.amount OR NEW.original_payment_id IS NOT NULL THEN
            PERFORM app.rf_fail('RF_PAYMENT_AMOUNT_OR_STATE',NEW.id);
        END IF;
    ELSIF NEW.transaction_type='refund' THEN
        IF i.status<>'paid' OR r.status<>'paid' THEN
            PERFORM app.rf_fail('RF_REFUND_NOT_PAID',NEW.id);
        END IF;
        SELECT * INTO orig FROM app.payments WHERE id=NEW.original_payment_id;
        IF NOT FOUND OR orig.transaction_type<>'settlement' OR orig.invoice_id<>i.id OR orig.payment_request_id<>r.id OR orig.method<>NEW.method OR NEW.amount<=0 THEN
            PERFORM app.rf_fail('RF_REFUND_ORIGINAL_INVALID',NEW.id);
        END IF;
        SELECT coalesce(sum(amount),0) INTO refunded FROM app.payments WHERE original_payment_id=orig.id AND transaction_type='refund';
        IF refunded+NEW.amount>orig.amount THEN
            PERFORM app.rf_fail('RF_REFUND_LIMIT',orig.id);
        END IF;
    ELSE
        PERFORM app.rf_fail('RF_PAYMENT_TYPE_UNSUPPORTED',NEW.id);
    END IF;
    IF NEW.method='cash' THEN
        SELECT * INTO sh FROM app.cash_shifts WHERE id=NEW.cash_shift_id FOR UPDATE;
        IF NOT FOUND OR sh.status<>'open' OR sh.cashier_id IS DISTINCT FROM NEW.cashier_id OR NEW.paid_at<sh.opened_at OR NEW.paid_at>clock_timestamp() THEN
            PERFORM app.rf_fail('RF_PAYMENT_CASH_SHIFT_INVALID',NEW.id);
        END IF;
    ELSE
        SELECT * INTO e FROM app.payment_events WHERE id=NEW.payment_event_id FOR UPDATE;
        IF NOT FOUND OR NOT e.verified OR e.status NOT IN ('received','review','processed') OR e.provider<>NEW.method OR e.amount<>NEW.amount OR e.payment_request_id IS DISTINCT FROM r.id THEN
            PERFORM app.rf_fail('RF_PAYMENT_EVENT_MISMATCH',NEW.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_event_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_EVENT_IMMUTABLE',OLD.id);
    END IF;
    IF EXISTS(SELECT 1 FROM app.payments WHERE payment_event_id=OLD.id) AND (ROW(NEW.id,NEW.provider,NEW.external_transaction_id,NEW.amount,NEW.verified,NEW.payment_request_id,NEW.reference) IS DISTINCT FROM ROW(OLD.id,OLD.provider,OLD.external_transaction_id,OLD.amount,OLD.verified,OLD.payment_request_id,OLD.reference) OR NEW.status<>'processed') THEN
        PERFORM app.rf_fail('RF_EVENT_IMMUTABLE',OLD.id);
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_request_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    i app.invoices%ROWTYPE;
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_REQUEST_IMMUTABLE',OLD.id);
    END IF;
    IF TG_OP='INSERT' THEN
        SELECT * INTO i FROM app.invoices WHERE id=NEW.invoice_id FOR UPDATE;
        IF NOT FOUND OR NEW.amount<>i.total_amount OR i.status NOT IN ('pending','review') OR NEW.status<>'pending' THEN
            PERFORM app.rf_fail('RF_REQUEST_AMOUNT_OR_STATE',NEW.id);
        END IF;
    ELSE
        IF ROW(NEW.id,NEW.invoice_id,NEW.method,NEW.amount,NEW.payment_code,NEW.request_key) IS DISTINCT FROM ROW(OLD.id,OLD.invoice_id,OLD.method,OLD.amount,OLD.payment_code,OLD.request_key) THEN
            PERFORM app.rf_fail('RF_REQUEST_IMMUTABLE',OLD.id);
        END IF;
        IF OLD.status IN ('paid','void','expired') THEN
            PERFORM app.rf_fail('RF_REQUEST_TERMINAL',OLD.id);
        END IF;
        IF NEW.status<>OLD.status AND NOT ((OLD.status='pending' AND NEW.status IN ('paid','void','expired','review')) OR (OLD.status='review' AND NEW.status IN ('paid','void','expired'))) THEN
            PERFORM app.rf_fail('RF_REQUEST_STATE',OLD.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_invoice_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_INVOICE_IMMUTABLE',OLD.id);
    END IF;
    IF TG_OP='INSERT' THEN
        IF NEW.status<>'pending' THEN
            PERFORM app.rf_fail('RF_INVOICE_STATE',NEW.id);
        END IF;
    ELSE
        IF ROW(NEW.id,NEW.session_id,NEW.version,NEW.invoice_code) IS DISTINCT FROM ROW(OLD.id,OLD.session_id,OLD.version,OLD.invoice_code) OR OLD.status IN ('paid','void') THEN
            PERFORM app.rf_fail('RF_INVOICE_IMMUTABLE',OLD.id);
        END IF;
        IF NEW.status<>OLD.status AND NOT ((OLD.status='pending' AND NEW.status IN ('paid','void','review')) OR (OLD.status='review' AND NEW.status IN ('paid','void','pending'))) THEN
            PERFORM app.rf_fail('RF_INVOICE_STATE',OLD.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_shift_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_SHIFT_IMMUTABLE',OLD.id);
    END IF;
    IF TG_OP='INSERT' THEN
        IF NEW.status<>'open' OR NEW.closed_at IS NOT NULL THEN
            PERFORM app.rf_fail('RF_SHIFT_STATE',NEW.id);
        END IF;
    ELSE
        IF OLD.status='closed' OR ROW(NEW.id,NEW.cashier_id,NEW.opening_cash,NEW.opened_at) IS DISTINCT FROM ROW(OLD.id,OLD.cashier_id,OLD.opening_cash,OLD.opened_at) THEN
            PERFORM app.rf_fail('RF_SHIFT_IMMUTABLE',OLD.id);
        END IF;
    END IF;
    IF NEW.closed_at IS NOT NULL AND (NEW.closed_at<NEW.opened_at OR NEW.status<>'closed') THEN
        PERFORM app.rf_fail('RF_SHIFT_STATE',NEW.id);
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_assert_shift(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    sh app.cash_shifts%ROWTYPE;
    cash_total numeric;
BEGIN
    SELECT * INTO sh FROM app.cash_shifts WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    IF sh.status='open' AND sh.closed_at IS NOT NULL THEN
        PERFORM app.rf_fail('RF_SHIFT_STATE',k);
    END IF;
    IF sh.status='closed' THEN
        SELECT coalesce(sum(CASE WHEN transaction_type='refund' THEN
        -amount
    ELSE
        amount END),0) INTO cash_total FROM app.payments WHERE cash_shift_id=k AND method='cash';
        IF sh.expected_cash IS DISTINCT FROM sh.opening_cash+cash_total OR sh.closed_at<sh.opened_at OR EXISTS(SELECT 1 FROM app.payments p WHERE p.cash_shift_id=k AND p.paid_at>sh.closed_at) THEN
            PERFORM app.rf_fail('RF_SHIFT_TOTAL_MISMATCH',k);
        END IF;
    END IF;
END $$;

CREATE FUNCTION app.rf_item_snapshot_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_ITEM_SNAPSHOT_IMMUTABLE',OLD.id);
    END IF;
    IF ROW(NEW.id,NEW.order_id,NEW.menu_item_id,NEW.recipe_id,NEW.station_id, NEW.parent_item_id,NEW.name_snapshot,NEW.base_price_snapshot,NEW.unit_price,NEW.allergy_snapshot,NEW.created_at) IS DISTINCT FROM ROW(OLD.id,OLD.order_id,OLD.menu_item_id,OLD.recipe_id,OLD.station_id, OLD.parent_item_id,OLD.name_snapshot,OLD.base_price_snapshot,OLD.unit_price,OLD.allergy_snapshot,OLD.created_at) OR (OLD.cost_snapshot IS NOT NULL AND NEW.cost_snapshot IS DISTINCT FROM OLD.cost_snapshot) OR (NEW.quantity<>OLD.quantity AND (OLD.status NOT IN ('pending','accepted') OR EXISTS(SELECT 1 FROM app.invoice_lines WHERE order_item_id=OLD.id))) THEN
        PERFORM app.rf_fail('RF_ITEM_SNAPSHOT_IMMUTABLE',OLD.id);
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_option_snapshot_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP<>'INSERT' THEN
        PERFORM app.rf_fail('RF_OPTION_SNAPSHOT_IMMUTABLE',OLD.id);
    END IF;
    IF NOT EXISTS(SELECT 1 FROM app.order_items WHERE id=NEW.order_item_id AND status='pending') THEN
        PERFORM app.rf_fail('RF_OPTION_ITEM_STATE',NEW.id);
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_append_only() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    RAISE EXCEPTION 'RF_APPEND_ONLY' USING ERRCODE='23514';
END $$;

CREATE FUNCTION app.rf_assert_stock(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    i app.ingredients%ROWTYPE;
    physical numeric;
    held numeric;
BEGIN
    SELECT * INTO i FROM app.ingredients WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT coalesce(sum(quantity_delta),0) INTO physical FROM app.stock_movements WHERE ingredient_id=k;
    SELECT coalesce(sum(quantity),0) INTO held FROM app.stock_reservations WHERE ingredient_id=k AND status='held';
    IF i.on_hand<>physical OR i.reserved_qty<>held THEN
        PERFORM app.rf_fail('RF_STOCK_LEDGER_MISMATCH',k);
    END IF;
END $$;

CREATE FUNCTION app.rf_reservation_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_RESERVATION_IMMUTABLE',OLD.id);
    END IF;
    IF TG_OP='UPDATE' THEN
        IF ROW(NEW.id,NEW.order_item_id,NEW.ingredient_id,NEW.unit_cost_at_reserve) IS DISTINCT FROM ROW(OLD.id,OLD.order_item_id,OLD.ingredient_id,OLD.unit_cost_at_reserve) OR OLD.status IN ('consumed','released') THEN
            PERFORM app.rf_fail('RF_RESERVATION_IMMUTABLE',OLD.id);
        END IF;
    ELSE
        IF NEW.status<>'held' THEN
            PERFORM app.rf_fail('RF_RESERVATION_STATE',NEW.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_session_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='DELETE' THEN
        PERFORM app.rf_fail('RF_SESSION_IMMUTABLE',OLD.id);
    END IF;
    IF TG_OP='INSERT' THEN
        IF NEW.status<>'active' OR NEW.closed_at IS NOT NULL OR NEW.paid_at IS NOT NULL OR NOT EXISTS(SELECT 1 FROM app.tables WHERE id=NEW.table_id AND is_active AND status='available') THEN
            PERFORM app.rf_fail('RF_SESSION_STATE',NEW.id);
        END IF;
    ELSE
        IF OLD.status='closed' OR ROW(NEW.id,NEW.table_id,NEW.opened_at,NEW.opened_by) IS DISTINCT FROM ROW(OLD.id,OLD.table_id,OLD.opened_at,OLD.opened_by) THEN
            PERFORM app.rf_fail('RF_SESSION_IMMUTABLE',OLD.id);
        END IF;
        IF NEW.status<>OLD.status AND NOT ((OLD.status='active' AND NEW.status IN ('checkout','review')) OR (OLD.status='checkout' AND NEW.status IN ('active','review','closed')) OR (OLD.status='review' AND NEW.status IN ('active','checkout','closed'))) THEN
            PERFORM app.rf_fail('RF_SESSION_STATE',OLD.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_assert_session(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    s app.table_sessions%ROWTYPE;
    n bigint;
BEGIN
    SELECT * INTO s FROM app.table_sessions WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT count(*) INTO n FROM app.invoices WHERE session_id=k AND status='paid';
    IF s.status='closed' THEN
        IF n<>1 OR s.closed_at IS NULL OR s.paid_at IS NULL OR s.closed_at<s.opened_at OR s.paid_at<s.opened_at OR s.closed_at<s.paid_at OR EXISTS(SELECT 1 FROM app.invoices WHERE session_id=k AND status IN ('pending','review')) THEN
            PERFORM app.rf_fail('RF_SESSION_CLOSE_UNPAID',k);
        END IF;
    ELSE
        IF n<>0 OR s.closed_at IS NOT NULL OR s.paid_at IS NOT NULL OR (s.status='active' AND EXISTS(SELECT 1 FROM app.invoices WHERE session_id=k AND status IN ('pending','review'))) THEN
            PERFORM app.rf_fail('RF_SESSION_STATE',k);
        END IF;
    END IF;
END $$;

CREATE FUNCTION app.rf_table_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
BEGIN
    IF TG_OP='INSERT' THEN
        IF NEW.status<>'available' THEN
            PERFORM app.rf_fail('RF_TABLE_STATE',NEW.id);
        END IF;
    ELSE
        IF OLD.status<>NEW.status AND NOT ((OLD.status='available' AND NEW.status='occupied') OR (OLD.status='occupied' AND NEW.status IN ('awaiting_payment','cleaning')) OR (OLD.status='awaiting_payment' AND NEW.status IN ('occupied','cleaning')) OR (OLD.status='cleaning' AND NEW.status='available')) THEN
            PERFORM app.rf_fail('RF_TABLE_STATE',NEW.id);
        END IF;
    END IF;
    RETURN NEW;
END $$;

CREATE FUNCTION app.rf_assert_table(k uuid) RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    t app.tables%ROWTYPE;
    s text;
BEGIN
    SELECT * INTO t FROM app.tables WHERE id=k;
    IF NOT FOUND THEN
        RETURN;
    END IF;
    SELECT status INTO s FROM app.table_sessions WHERE table_id=k AND status IN ('active','checkout','review');
    IF s IS NULL THEN
        IF t.status NOT IN ('available','cleaning') THEN
            PERFORM app.rf_fail('RF_TABLE_SESSION_MISMATCH',k);
        END IF;
    ELSIF NOT t.is_active OR (s='active' AND t.status<>'occupied') OR (s='checkout' AND t.status<>'awaiting_payment') OR (s='review' AND t.status NOT IN ('occupied','awaiting_payment')) THEN
        PERFORM app.rf_fail('RF_TABLE_SESSION_MISMATCH',k);
    END IF;
END $$;

CREATE FUNCTION app.rf_deferred_check() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,app AS $$
DECLARE
    k uuid;
    parent_id uuid;
    x record;
BEGIN
    IF TG_TABLE_NAME='ingredients' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_stock(NEW.id);
        END IF;
    ELSIF TG_TABLE_NAME IN ('stock_movements','stock_reservations') THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_stock(NEW.ingredient_id);
        END IF;
        IF TG_OP<>'INSERT' THEN
            PERFORM app.rf_assert_stock(OLD.ingredient_id);
        END IF;
    ELSIF TG_TABLE_NAME='invoices' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_invoice(NEW.id);
            PERFORM app.rf_assert_session(NEW.session_id);
            FOR x IN SELECT id FROM app.payment_requests WHERE invoice_id=NEW.id LOOP
                PERFORM app.rf_assert_request(x.id);
            END LOOP;
        END IF;
    ELSIF TG_TABLE_NAME='invoice_lines' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_invoice(NEW.invoice_id);
        END IF;
        IF TG_OP<>'INSERT' THEN
            PERFORM app.rf_assert_invoice(OLD.invoice_id);
        END IF;
    ELSIF TG_TABLE_NAME='payment_requests' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_request(NEW.id);
            PERFORM app.rf_assert_invoice(NEW.invoice_id);
        END IF;
    ELSIF TG_TABLE_NAME='payments' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_payment(NEW.id);
            PERFORM app.rf_assert_request(NEW.payment_request_id);
            PERFORM app.rf_assert_invoice(NEW.invoice_id);
            IF NEW.cash_shift_id IS NOT NULL THEN
                PERFORM app.rf_assert_shift(NEW.cash_shift_id);
            END IF;
        END IF;
    ELSIF TG_TABLE_NAME='payment_events' THEN
        IF TG_OP<>'DELETE' THEN
            FOR x IN SELECT id FROM app.payments WHERE payment_event_id=NEW.id LOOP
                PERFORM app.rf_assert_payment(x.id);
            END LOOP;
            IF EXISTS(SELECT 1 FROM app.payment_events e WHERE e.id=NEW.id AND e.status='processed' AND (NOT e.verified OR e.payment_request_id IS NULL OR NOT EXISTS (SELECT 1 FROM app.payments p WHERE p.payment_event_id=e.id))) THEN
                PERFORM app.rf_fail('RF_EVENT_PROCESSED_WITHOUT_PAYMENT',NEW.id);
            END IF;
        END IF;
    ELSIF TG_TABLE_NAME='cash_shifts' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_shift(NEW.id);
        END IF;
    ELSIF TG_TABLE_NAME='table_sessions' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_session(NEW.id);
            PERFORM app.rf_assert_table(NEW.table_id);
        END IF;
        IF TG_OP<>'INSERT' THEN
            PERFORM app.rf_assert_table(OLD.table_id);
        END IF;
    ELSIF TG_TABLE_NAME='tables' THEN
        IF TG_OP<>'DELETE' THEN
            PERFORM app.rf_assert_table(NEW.id);
        END IF;
    END IF;
    RETURN NULL;
END $$;

DO $$
DECLARE
    x record;
BEGIN
    FOR x IN SELECT id FROM app.ingredients LOOP
        PERFORM app.rf_assert_stock(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.invoices LOOP
        PERFORM app.rf_assert_invoice(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.payment_requests LOOP
        PERFORM app.rf_assert_request(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.payments LOOP
        PERFORM app.rf_assert_payment(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.cash_shifts LOOP
        PERFORM app.rf_assert_shift(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.table_sessions LOOP
        PERFORM app.rf_assert_session(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.tables LOOP
        PERFORM app.rf_assert_table(x.id);
    END LOOP;
    FOR x IN SELECT id FROM app.payment_events e WHERE e.status='processed' AND (NOT e.verified OR e.payment_request_id IS NULL OR NOT EXISTS (SELECT 1 FROM app.payments p WHERE p.payment_event_id=e.id)) LOOP
        PERFORM app.rf_fail('RF_EVENT_PROCESSED_WITHOUT_PAYMENT',x.id);
    END LOOP;
END $$;

DO $$
DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['tables','table_sessions','orders','order_items','order_item_options', 'ingredients','stock_movements','stock_reservations','invoices','invoice_lines','payment_requests', 'payment_events','payments','cash_shifts'] LOOP
        EXECUTE format('CREATE TRIGGER rf_00_write_gate BEFORE INSERT OR UPDATE OR DELETE ON app.%I FOR EACH STATEMENT EXECUTE FUNCTION app.rf_write_gate()',t);
        EXECUTE format('CREATE TRIGGER rf_no_truncate BEFORE TRUNCATE ON app.%I FOR EACH STATEMENT EXECUTE FUNCTION app.rf_append_only()',t);
    END LOOP;
    FOREACH t IN ARRAY ARRAY['tables','table_sessions','ingredients','stock_movements','stock_reservations', 'invoices','invoice_lines','payment_requests','payment_events','payments','cash_shifts'] LOOP
        EXECUTE format('CREATE CONSTRAINT TRIGGER rf_final_integrity AFTER INSERT OR UPDATE OR DELETE ON app.%I DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION app.rf_deferred_check()',t);
    END LOOP;
END $$;

CREATE TRIGGER rf_payment_insert BEFORE INSERT ON app.payments FOR EACH ROW EXECUTE FUNCTION app.rf_payment_insert();

CREATE TRIGGER rf_payment_append_only BEFORE UPDATE OR DELETE ON app.payments FOR EACH ROW EXECUTE FUNCTION app.rf_append_only();

CREATE TRIGGER rf_movement_append_only BEFORE UPDATE OR DELETE ON app.stock_movements FOR EACH ROW EXECUTE FUNCTION app.rf_append_only();

CREATE TRIGGER rf_event_guard BEFORE UPDATE OR DELETE ON app.payment_events FOR EACH ROW EXECUTE FUNCTION app.rf_event_guard();

CREATE TRIGGER rf_request_guard BEFORE INSERT OR UPDATE OR DELETE ON app.payment_requests FOR EACH ROW EXECUTE FUNCTION app.rf_request_guard();

CREATE TRIGGER rf_invoice_guard BEFORE INSERT OR UPDATE OR DELETE ON app.invoices FOR EACH ROW EXECUTE FUNCTION app.rf_invoice_guard();

CREATE TRIGGER rf_shift_guard BEFORE INSERT OR UPDATE OR DELETE ON app.cash_shifts FOR EACH ROW EXECUTE FUNCTION app.rf_shift_guard();

CREATE TRIGGER rf_item_snapshot_guard BEFORE UPDATE OR DELETE ON app.order_items FOR EACH ROW EXECUTE FUNCTION app.rf_item_snapshot_guard();

CREATE TRIGGER rf_option_snapshot_guard BEFORE INSERT OR UPDATE OR DELETE ON app.order_item_options FOR EACH ROW EXECUTE FUNCTION app.rf_option_snapshot_guard();

CREATE TRIGGER rf_reservation_guard BEFORE INSERT OR UPDATE OR DELETE ON app.stock_reservations FOR EACH ROW EXECUTE FUNCTION app.rf_reservation_guard();

CREATE TRIGGER rf_session_guard BEFORE INSERT OR UPDATE OR DELETE ON app.table_sessions FOR EACH ROW EXECUTE FUNCTION app.rf_session_guard();

CREATE TRIGGER rf_table_guard BEFORE INSERT OR UPDATE ON app.tables FOR EACH ROW EXECUTE FUNCTION app.rf_table_guard();

COMMIT;
