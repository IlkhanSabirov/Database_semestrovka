-- 1. Стоимость заказа с учётом скидки
CREATE OR REPLACE FUNCTION order_total(p_order_id INTEGER)
RETURNS NUMERIC(12,2)
LANGUAGE plpgsql
AS $$
DECLARE
    v_discount NUMERIC(4,1);
    v_subtotal NUMERIC(14,2);
BEGIN
    SELECT discount_percent INTO v_discount
    FROM orders
    WHERE order_id = p_order_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    SELECT COALESCE(SUM(quantity * unit_price), 0) INTO v_subtotal
    FROM order_items
    WHERE order_id = p_order_id;

    RETURN ROUND(v_subtotal * (1 - v_discount / 100), 2);
END;
$$;

-- 2. Отчёт по типам мероприятий за период (без отменённых заказов)
CREATE OR REPLACE FUNCTION event_type_report(p_date_from DATE, p_date_to DATE)
RETURNS TABLE (
    event_type VARCHAR,
    orders_count BIGINT,
    guests_total BIGINT,
    revenue NUMERIC,
    paid_total NUMERIC
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_date_from IS NULL OR p_date_to IS NULL THEN
        RAISE EXCEPTION 'Границы периода должны быть заданы';
    END IF;
    IF p_date_from > p_date_to THEN
        RAISE EXCEPTION 'Начало периода (%) позже его конца (%)', p_date_from, p_date_to;
    END IF;

    RETURN QUERY
    SELECT et.name,
        COUNT(o.order_id),
        COALESCE(SUM(o.guests_count), 0),
        COALESCE(SUM(order_total(o.order_id)), 0),
        COALESCE(SUM((SELECT SUM(p.amount) FROM payments p WHERE p.order_id = o.order_id)), 0)
    FROM event_types et
    LEFT JOIN orders o
        ON o.event_type_id = et.event_type_id
        AND o.event_date BETWEEN p_date_from AND p_date_to
        AND o.status_id <> (SELECT status_id FROM order_statuses WHERE code = 'cancelled')
    GROUP BY et.event_type_id, et.name
    ORDER BY et.event_type_id;
END;
$$;

-- 3. Добавить блюдо в заказ, возвращает новую стоимость заказа
CREATE OR REPLACE FUNCTION add_dish_to_order(p_order_id INTEGER, p_dish_id INTEGER, p_quantity INTEGER)
RETURNS NUMERIC(12,2)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_price NUMERIC(10,2);
    v_available BOOLEAN;
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество порций должно быть больше нуля (передано: %)', p_quantity;
    END IF;

    SELECT s.code INTO v_status
    FROM orders o
    JOIN order_statuses s ON s.status_id = o.status_id
    WHERE o.order_id = p_order_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ № % не найден', p_order_id;
    END IF;
    IF v_status NOT IN ('new', 'confirmed') THEN
        RAISE EXCEPTION 'Заказ № % нельзя изменить: статус «%»', p_order_id,
            (SELECT name FROM order_statuses WHERE code = v_status);
    END IF;

    SELECT price, is_available INTO v_price, v_available
    FROM dishes
    WHERE dish_id = p_dish_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Блюдо № % не найдено', p_dish_id;
    END IF;
    IF NOT v_available THEN
        RAISE EXCEPTION 'Блюдо № % снято с продажи', p_dish_id;
    END IF;

    INSERT INTO order_items (order_id, dish_id, quantity, unit_price)
    VALUES (p_order_id, p_dish_id, p_quantity, v_price)
    ON CONFLICT (order_id, dish_id)
    DO UPDATE SET quantity = order_items.quantity + EXCLUDED.quantity;

    RETURN order_total(p_order_id);
END;
$$;
