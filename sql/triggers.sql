-- 1. Вместимость площадки и ответственный менеджер
CREATE OR REPLACE FUNCTION trg_orders_check()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_capacity INTEGER;
    v_position VARCHAR(50);
    v_active BOOLEAN;
BEGIN
    -- гостей не больше вместимости
    IF NEW.venue_id IS NOT NULL AND (TG_OP = 'INSERT'
        OR NEW.venue_id IS DISTINCT FROM OLD.venue_id
        OR NEW.guests_count <> OLD.guests_count) THEN

        SELECT capacity INTO v_capacity FROM venues WHERE venue_id = NEW.venue_id;
        IF NEW.guests_count > v_capacity THEN
            RAISE EXCEPTION 'Гостей (%) больше, чем вмещает площадка № % (%)',
                NEW.guests_count, NEW.venue_id, v_capacity;
        END IF;
    END IF;

    -- ответственный: работающий менеджер
    IF TG_OP = 'INSERT' OR NEW.manager_id <> OLD.manager_id THEN
        SELECT p.name, e.is_active INTO v_position, v_active
        FROM employees e
        JOIN positions p ON p.position_id = e.position_id
        WHERE e.employee_id = NEW.manager_id;

        IF v_position <> 'Менеджер' THEN
            RAISE EXCEPTION 'Сотрудник № % не менеджер (должность: %)', NEW.manager_id, v_position;
        END IF;
        IF NOT v_active THEN
            RAISE EXCEPTION 'Менеджер № % уволен и не может вести заказ', NEW.manager_id;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS orders_check ON orders;
CREATE TRIGGER orders_check
BEFORE INSERT OR UPDATE ON orders
FOR EACH ROW
EXECUTE FUNCTION trg_orders_check();

-- 2. Сотрудник работает и свободен в этот день
CREATE OR REPLACE FUNCTION trg_order_staff_check()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_date DATE;
    v_other INTEGER;
BEGIN
    IF NOT (SELECT is_active FROM employees WHERE employee_id = NEW.employee_id) THEN
        RAISE EXCEPTION 'Сотрудник № % уволен, назначить его нельзя', NEW.employee_id;
    END IF;

    SELECT event_date INTO v_event_date FROM orders WHERE order_id = NEW.order_id;

    SELECT o.order_id INTO v_other
    FROM order_staff os
    JOIN orders o ON o.order_id = os.order_id
    JOIN order_statuses s ON s.status_id = o.status_id
    WHERE os.employee_id = NEW.employee_id
    AND o.event_date = v_event_date
    AND o.order_id <> NEW.order_id
    AND s.code <> 'cancelled'
    LIMIT 1;

    IF v_other IS NOT NULL THEN
        RAISE EXCEPTION 'Сотрудник № % уже работает % на заказе № %',
            NEW.employee_id, v_event_date, v_other;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS order_staff_check ON order_staff;
CREATE TRIGGER order_staff_check
BEFORE INSERT OR UPDATE ON order_staff
FOR EACH ROW
EXECUTE FUNCTION trg_order_staff_check();

-- 3. Нет переплаты и оплаты отменённого заказа
CREATE OR REPLACE FUNCTION trg_payments_check()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_total NUMERIC(12,2);
    v_paid NUMERIC(12,2);
BEGIN
    SELECT s.code INTO v_status
    FROM orders o
    JOIN order_statuses s ON s.status_id = o.status_id
    WHERE o.order_id = NEW.order_id;

    IF v_status = 'cancelled' THEN
        RAISE EXCEPTION 'Заказ № % отменён, платёж не принимается', NEW.order_id;
    END IF;

    v_total := order_total(NEW.order_id);
    SELECT COALESCE(SUM(amount), 0) INTO v_paid FROM payments WHERE order_id = NEW.order_id;

    IF v_paid + NEW.amount > v_total THEN
        RAISE EXCEPTION 'Переплата по заказу № %: стоимость %, уже оплачено %, платёж %',
            NEW.order_id, v_total, v_paid, NEW.amount;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS payments_check ON payments;
CREATE TRIGGER payments_check
BEFORE INSERT ON payments
FOR EACH ROW
EXECUTE FUNCTION trg_payments_check();

-- 4. Смена статуса после оплаты
CREATE OR REPLACE FUNCTION trg_payments_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_paid NUMERIC(12,2);
BEGIN
    SELECT s.code INTO v_status
    FROM orders o
    JOIN order_statuses s ON s.status_id = o.status_id
    WHERE o.order_id = NEW.order_id;

    IF v_status NOT IN ('new', 'confirmed') THEN
        RETURN NULL;
    END IF;

    SELECT SUM(amount) INTO v_paid FROM payments WHERE order_id = NEW.order_id;

    IF v_paid >= order_total(NEW.order_id) THEN
        UPDATE orders
        SET status_id = (SELECT status_id FROM order_statuses WHERE code = 'paid')
        WHERE order_id = NEW.order_id;
    ELSIF v_status = 'new' THEN
        UPDATE orders
        SET status_id = (SELECT status_id FROM order_statuses WHERE code = 'confirmed')
        WHERE order_id = NEW.order_id;
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS payments_status ON payments;
CREATE TRIGGER payments_status
AFTER INSERT ON payments
FOR EACH ROW
EXECUTE FUNCTION trg_payments_status();

-- 5. Аудит изменений заказов
CREATE OR REPLACE FUNCTION trg_orders_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (table_name, operation, record_id, old_data, new_data)
        VALUES (TG_TABLE_NAME, TG_OP, NEW.order_id, NULL, to_jsonb(NEW));
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_log (table_name, operation, record_id, old_data, new_data)
        VALUES (TG_TABLE_NAME, TG_OP, NEW.order_id, to_jsonb(OLD), to_jsonb(NEW));
    ELSE
        INSERT INTO audit_log (table_name, operation, record_id, old_data, new_data)
        VALUES (TG_TABLE_NAME, TG_OP, OLD.order_id, to_jsonb(OLD), NULL);
    END IF;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS orders_audit ON orders;
CREATE TRIGGER orders_audit
AFTER INSERT OR UPDATE OR DELETE ON orders
FOR EACH ROW
EXECUTE FUNCTION trg_orders_audit();
