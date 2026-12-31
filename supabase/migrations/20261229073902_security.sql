BEGIN;
-- Backend-only design: no Data API exposure. Group role, login is provisioned separately.
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='restoflow_backend') THEN CREATE ROLE restoflow_backend NOLOGIN NOBYPASSRLS; END IF; END $$;
REVOKE ALL ON SCHEMA app FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL TABLES IN SCHEMA app FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA app FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA app REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA app REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA app TO restoflow_backend;
DO $$ DECLARE t record; BEGIN
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='app' LOOP
  EXECUTE format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY',t.tablename);
  EXECUTE format('CREATE POLICY backend_access ON app.%I FOR ALL TO restoflow_backend USING (true) WITH CHECK (true)',t.tablename);
  EXECUTE format('GRANT SELECT, INSERT ON app.%I TO restoflow_backend',t.tablename);
  IF t.tablename NOT IN ('stock_movements','item_status_events','audit_logs','payments') THEN EXECUTE format('GRANT UPDATE ON app.%I TO restoflow_backend',t.tablename); END IF;
 END LOOP;
END $$;
-- Management of join rows; no delete permission on business history by default.
GRANT DELETE ON app.staff_roles,app.ingredient_allergens,app.unit_conversions,app.option_recipe_deltas TO restoflow_backend;
GRANT SELECT ON app.v_inventory_summary,app.v_low_stock,app.v_kitchen_queue,app.v_daily_revenue TO restoflow_backend;
-- No auth.uid() policy: guest token and Supabase JWT validated by NestJS per request.
DO $$
DECLARE
    f record;
BEGIN
    FOR f IN
        SELECT p.oid::regprocedure AS sig
        FROM pg_proc p
        JOIN pg_namespace n
            ON n.oid = p.pronamespace
        WHERE n.nspname = 'app'
        AND p.proname LIKE 'rf\_%' ESCAPE '\'
    LOOP
        EXECUTE format(
            'REVOKE ALL ON FUNCTION %s
             FROM PUBLIC, anon, authenticated, service_role',
            f.sig
        );

        EXECUTE format(
            'GRANT EXECUTE ON FUNCTION %s
             TO restoflow_backend',
            f.sig
        );
    END LOOP;
END $$;
COMMIT;
