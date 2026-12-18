-- 1. 10 самых дорогих блюд, которые сейчас есть в продаже
SELECT name, price, weight_g
FROM dishes
WHERE is_available
ORDER BY price DESC
LIMIT 10;

-- 2. Предстоящие мероприятия: клиент, тип, менеджер и статус заказа
SELECT o.order_id,
    o.event_date,
    et.name AS event_type,
    c.full_name AS client,
    e.full_name AS manager,
    s.name AS status,
    o.guests_count
FROM orders o
JOIN clients c ON c.client_id = o.client_id
JOIN event_types et ON et.event_type_id = o.event_type_id
JOIN employees e ON e.employee_id = o.manager_id
JOIN order_statuses s ON s.status_id = o.status_id
WHERE o.event_date >= CURRENT_DATE
ORDER BY o.event_date;

-- 3. Загрузка персонала в 2026 году: число мероприятий, часы и начисления по ставке
SELECT e.full_name,
    p.name AS position,
    COUNT(*) AS events,
    SUM(os.hours) AS hours,
    ROUND(SUM(os.hours * e.hourly_rate), 2) AS earned
FROM employees e
JOIN positions p ON p.position_id = e.position_id
JOIN order_staff os ON os.employee_id = e.employee_id
JOIN orders o ON o.order_id = os.order_id
WHERE o.event_date BETWEEN '2026-01-01' AND '2026-12-31'
GROUP BY e.employee_id, e.full_name, p.name
ORDER BY hours DESC;

-- 4. Клиенты, которые зарегистрировались, но не сделали ни одного заказа
SELECT c.client_id, c.full_name, c.phone, c.email, c.registered_at
FROM clients c
LEFT JOIN orders o ON o.client_id = c.client_id
WHERE o.order_id IS NULL
ORDER BY c.registered_at;

-- 5. Блюда, которые ни разу не заказывали
SELECT d.dish_id, d.name, dc.name AS category, d.price
FROM dishes d
JOIN dish_categories dc ON dc.category_id = d.category_id
LEFT JOIN order_items oi ON oi.dish_id = d.dish_id
WHERE oi.order_id IS NULL
ORDER BY dc.name, d.name;

-- 6. Менеджеры, у которых выполненных заказов больше 15: число заказов и выручка
SELECT e.full_name AS manager,
    COUNT(*) AS done_orders,
    SUM(order_total(o.order_id)) AS revenue,
    ROUND(AVG(order_total(o.order_id)), 2) AS avg_check
FROM orders o
JOIN employees e ON e.employee_id = o.manager_id
JOIN order_statuses s ON s.status_id = o.status_id
WHERE s.code = 'done'
GROUP BY e.employee_id, e.full_name
HAVING COUNT(*) > 15
ORDER BY revenue DESC;

-- 7. Площадки, где прошло не меньше 6 мероприятий, и средняя заполняемость
SELECT v.name,
    v.capacity,
    COUNT(o.order_id) AS events,
    ROUND(AVG(o.guests_count), 1) AS avg_guests,
    ROUND(AVG(o.guests_count) * 100.0 / v.capacity, 1) AS avg_fill_pct
FROM venues v
JOIN orders o ON o.venue_id = v.venue_id
GROUP BY v.venue_id, v.name, v.capacity
HAVING COUNT(o.order_id) >= 6
ORDER BY events DESC;

-- 8. Заказы, где гостей больше среднего по всем заказам, и на сколько больше
SELECT o.order_id,
    o.event_date,
    o.guests_count,
    o.guests_count - (SELECT ROUND(AVG(guests_count)) FROM orders) AS above_avg
FROM orders o
WHERE o.guests_count > (SELECT AVG(guests_count) FROM orders)
ORDER BY above_avg DESC
LIMIT 15;

-- 9. Подтверждённые и оплаченные заказы, на которые ещё не назначен персонал
SELECT o.order_id, o.event_date, o.guests_count, s.name AS status
FROM orders o
JOIN order_statuses s ON s.status_id = o.status_id
WHERE s.code IN ('confirmed', 'paid')
AND NOT EXISTS (SELECT 1 FROM order_staff os WHERE os.order_id = o.order_id)
ORDER BY o.event_date;

-- 10. Задолженность клиентов по действующим заказам: стоимость, оплачено, остаток
WITH totals AS (
    SELECT o.order_id, o.client_id, o.event_date, order_total(o.order_id) AS total
    FROM orders o
    JOIN order_statuses s ON s.status_id = o.status_id
    WHERE s.code IN ('new', 'confirmed', 'paid')
),
paid AS (
    SELECT order_id, SUM(amount) AS paid
    FROM payments
    GROUP BY order_id
)
SELECT t.order_id,
    c.full_name,
    t.event_date,
    t.total,
    COALESCE(p.paid, 0) AS paid,
    t.total - COALESCE(p.paid, 0) AS debt
FROM totals t
JOIN clients c ON c.client_id = t.client_id
LEFT JOIN paid p ON p.order_id = t.order_id
WHERE t.total - COALESCE(p.paid, 0) > 0
ORDER BY t.event_date;

-- 11. Топ-3 блюда в каждой категории по выручке
SELECT category, dish, revenue, rnk
FROM (
    SELECT dc.name AS category,
        d.name AS dish,
        SUM(oi.quantity * oi.unit_price) AS revenue,
        RANK() OVER (PARTITION BY dc.category_id
                        ORDER BY SUM(oi.quantity * oi.unit_price) DESC) AS rnk
    FROM order_items oi
    JOIN dishes d ON d.dish_id = oi.dish_id
    JOIN dish_categories dc ON dc.category_id = d.category_id
    GROUP BY dc.category_id, dc.name, d.dish_id, d.name
) ranked
WHERE rnk <= 3
ORDER BY category, rnk;

-- 12. Поступления по месяцам 2026 года и накопительный итог
SELECT to_char(date_trunc('month', paid_at), 'YYYY-MM') AS month,
    SUM(amount) AS received,
    SUM(SUM(amount)) OVER (ORDER BY date_trunc('month', paid_at)) AS running_total
FROM payments
WHERE paid_at >= '2026-01-01' AND paid_at < '2027-01-01'
GROUP BY date_trunc('month', paid_at)
ORDER BY month;

-- 13. Клиенты, которые заказывали в 2025 году, но не вернулись в 2026
SELECT c.client_id, c.full_name, c.phone
FROM clients c
JOIN orders o ON o.client_id = c.client_id
WHERE o.event_date BETWEEN '2025-01-01' AND '2025-12-31'
EXCEPT
SELECT c.client_id, c.full_name, c.phone
FROM clients c
JOIN orders o ON o.client_id = c.client_id
WHERE o.event_date >= '2026-01-01'
ORDER BY full_name;

-- 14. Заказы 2026 года: размер мероприятия, день недели, срок оформления, клиент «Фамилия И. О.»
SELECT o.order_id,
    split_part(c.full_name, ' ', 1) || ' '
        || left(split_part(c.full_name, ' ', 2), 1) || '. '
        || left(split_part(c.full_name, ' ', 3), 1) || '.' AS client_short,
    o.event_date,
    CASE EXTRACT(ISODOW FROM o.event_date)
        WHEN 6 THEN 'суббота'
        WHEN 7 THEN 'воскресенье'
        ELSE 'будний день'
    END AS day_kind,
    o.event_date - o.created_at::date AS days_in_advance,
    CASE
        WHEN o.guests_count < 30 THEN 'малое'
        WHEN o.guests_count < 100 THEN 'среднее'
        ELSE 'крупное'
    END AS size_group,
    COALESCE(o.comment, '-') AS comment
FROM orders o
JOIN clients c ON c.client_id = o.client_id
WHERE EXTRACT(YEAR FROM o.event_date) = 2026
ORDER BY o.event_date;

-- 15. Сводка по заказу: клиент, тип, место, стоимость, оплачено, остаток, статус
CREATE OR REPLACE VIEW v_order_summary AS
SELECT o.order_id,
    o.event_date,
    c.full_name AS client,
    et.name AS event_type,
    COALESCE(v.name, o.event_address) AS place,
    o.guests_count,
    order_total(o.order_id) AS total,
    COALESCE(pay.paid, 0) AS paid,
    order_total(o.order_id) - COALESCE(pay.paid, 0) AS debt,
    s.name AS status
FROM orders o
JOIN clients c ON c.client_id = o.client_id
JOIN event_types et ON et.event_type_id = o.event_type_id
JOIN order_statuses s ON s.status_id = o.status_id
LEFT JOIN venues v ON v.venue_id = o.venue_id
LEFT JOIN (SELECT order_id, SUM(amount) AS paid
        FROM payments
        GROUP BY order_id) pay ON pay.order_id = o.order_id;

-- Пять самых дорогих выполненных заказов
SELECT order_id, event_date, client, event_type, place, total
FROM v_order_summary
WHERE status = 'Выполнен'
ORDER BY total DESC
LIMIT 5;
