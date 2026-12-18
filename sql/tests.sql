-- Тесты триггеров

BEGIN;

-- Сотрудники: 1 менеджер, 6 уволенный менеджер, 19 и 31 официанты, 32 уволенный официант
-- Площадка 1 вмещает 120 гостей

-- Триггер 1. orders_check (BEFORE INSERT/UPDATE на orders)

-- 1.1 Корректно: 100 гостей на площадке вместимостью 120, менеджер работает
INSERT INTO orders (client_id, manager_id, event_type_id, venue_id, event_date, guests_count, comment)
VALUES (1, 1, 2, 1, CURRENT_DATE + 30, 100, 'ТЕСТ-1');

INSERT INTO orders (client_id, manager_id, event_type_id, venue_id, event_date, guests_count, comment)
VALUES (2, 1, 3, 1, CURRENT_DATE + 30, 40, 'ТЕСТ-2');

SELECT order_id, venue_id, guests_count, manager_id, comment
FROM orders
WHERE comment IN ('ТЕСТ-1', 'ТЕСТ-2')
ORDER BY order_id;

-- 1.2 Отклоняется: 150 гостей на площадке вместимостью 120
DO $$
BEGIN
    INSERT INTO orders (client_id, manager_id, event_type_id, venue_id, event_date, guests_count)
    VALUES (1, 1, 2, 1, CURRENT_DATE + 30, 150);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 1.3 Отклоняется: UPDATE увеличивает число гостей сверх вместимости
DO $$
BEGIN
    UPDATE orders SET guests_count = 130 WHERE comment = 'ТЕСТ-1';
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 1.4 Отклоняется: ответственный - официант, а не менеджер
DO $$
BEGIN
    INSERT INTO orders (client_id, manager_id, event_type_id, venue_id, event_date, guests_count)
    VALUES (1, 19, 2, 1, CURRENT_DATE + 30, 50);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 1.5 Отклоняется: ответственный - уволенный менеджер
DO $$
BEGIN
    INSERT INTO orders (client_id, manager_id, event_type_id, venue_id, event_date, guests_count)
    VALUES (1, 6, 2, 1, CURRENT_DATE + 30, 50);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- Триггер 2. order_staff_check (BEFORE INSERT/UPDATE на order_staff)

-- 2.1 Корректно: работающий официант назначен на заказ ТЕСТ-1
INSERT INTO order_staff (order_id, employee_id, hours)
VALUES ((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1'), 31, 6);

SELECT os.order_id, os.employee_id, e.full_name, os.hours
FROM order_staff os
JOIN employees e ON e.employee_id = os.employee_id
WHERE os.order_id = (SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1');

-- 2.2 Отклоняется: тот же официант на другой заказ в тот же день
DO $$
BEGIN
    INSERT INTO order_staff (order_id, employee_id, hours)
    VALUES ((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-2'), 31, 4);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 2.3 Отклоняется: назначение уволенного сотрудника
DO $$
BEGIN
    INSERT INTO order_staff (order_id, employee_id, hours)
    VALUES ((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-2'), 32, 4);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- Триггеры 3 и 4. payments_check (BEFORE INSERT) и payments_status (AFTER INSERT)

-- Наполняем заказ ТЕСТ-1 блюдами (функция add_dish_to_order), стоимость заказа:
SELECT add_dish_to_order((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1'), 9, 100) AS total_after_1,
    add_dish_to_order((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1'), 47, 150) AS total_after_2;

-- Статус до оплаты:
SELECT o.order_id, s.name AS status, order_total(o.order_id) AS total
FROM orders o JOIN order_statuses s ON s.status_id = o.status_id
WHERE o.comment = 'ТЕСТ-1';

-- 3.1 / 4.1 Корректно: предоплата 30 000, статус станет «Подтверждён»
INSERT INTO payments (order_id, method_id, amount)
VALUES ((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1'), 1, 30000);

SELECT o.order_id, s.name AS status,
    (SELECT SUM(amount) FROM payments p WHERE p.order_id = o.order_id) AS paid
FROM orders o JOIN order_statuses s ON s.status_id = o.status_id
WHERE o.comment = 'ТЕСТ-1';

-- 3.2 Отклоняется: платёж больше остатка к оплате
DO $$
BEGIN
    INSERT INTO payments (order_id, method_id, amount)
    VALUES ((SELECT order_id FROM orders WHERE comment = 'ТЕСТ-1'), 1, 100000);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 3.3 Отклоняется: платёж по отменённому заказу
DO $$
BEGIN
    INSERT INTO payments (order_id, method_id, amount)
    VALUES ((SELECT MIN(o.order_id) FROM orders o
            JOIN order_statuses s ON s.status_id = o.status_id
            WHERE s.code = 'cancelled'), 2, 1000);
    RAISE NOTICE 'ОШИБКА ТЕСТА: операция прошла';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Отклонено: %', SQLERRM;
END;
$$;

-- 3.4 / 4.2 Корректно: доплата остатка, статус станет «Оплачен»
INSERT INTO payments (order_id, method_id, amount)
SELECT o.order_id, 4, order_total(o.order_id) - 30000
FROM orders o
WHERE o.comment = 'ТЕСТ-1';

SELECT o.order_id, s.name AS status, order_total(o.order_id) AS total,
    (SELECT SUM(amount) FROM payments p WHERE p.order_id = o.order_id) AS paid
FROM orders o JOIN order_statuses s ON s.status_id = o.status_id
WHERE o.comment = 'ТЕСТ-1';

-- Триггер 5. orders_audit (AFTER INSERT/UPDATE/DELETE на orders)

-- 5.1 Корректно: изменение и удаление заказа ТЕСТ-2 попадают в журнал
UPDATE orders SET guests_count = 45 WHERE comment = 'ТЕСТ-2';
DELETE FROM orders WHERE comment = 'ТЕСТ-2';

-- 5.2 Отклонённое изменение (1.3, гостей больше вместимости) в журнал не попало:
-- по заказу ТЕСТ-1 в журнале только INSERT и две смены статуса от триггера оплаты
SELECT log_id,
    record_id,
    operation,
    old_data ->> 'guests_count' AS old_guests,
    new_data ->> 'guests_count' AS new_guests,
    old_data ->> 'status_id' AS old_status,
    new_data ->> 'status_id' AS new_status,
    changed_by
FROM audit_log
ORDER BY log_id;

ROLLBACK;
