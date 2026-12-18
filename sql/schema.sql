-- Удаляем старые таблицы, чтобы скрипт выполнялся с нуля

DROP TABLE IF EXISTS audit_log CASCADE;
DROP TABLE IF EXISTS payments CASCADE;
DROP TABLE IF EXISTS order_staff CASCADE;
DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS dishes CASCADE;
DROP TABLE IF EXISTS employees CASCADE;
DROP TABLE IF EXISTS clients CASCADE;
DROP TABLE IF EXISTS venues CASCADE;
DROP TABLE IF EXISTS payment_methods CASCADE;
DROP TABLE IF EXISTS order_statuses CASCADE;
DROP TABLE IF EXISTS positions CASCADE;
DROP TABLE IF EXISTS dish_categories CASCADE;
DROP TABLE IF EXISTS event_types CASCADE;

-- Типы мероприятий
CREATE TABLE event_types (
    event_type_id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE,
    description TEXT
);

-- Категории блюд
CREATE TABLE dish_categories (
    category_id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE
);

-- Должности сотрудников
CREATE TABLE positions (
    position_id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE
);

-- Статусы заказа (code используется в триггерах и функциях)
CREATE TABLE order_statuses (
    status_id SERIAL PRIMARY KEY,
    code VARCHAR(20) NOT NULL UNIQUE CHECK (code IN ('new', 'confirmed', 'paid', 'done', 'cancelled')),
    name VARCHAR(50) NOT NULL UNIQUE
);

-- Способы оплаты
CREATE TABLE payment_methods (
    method_id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE
);

-- Площадки
CREATE TABLE venues (
    venue_id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    address VARCHAR(200) NOT NULL,
    capacity INTEGER NOT NULL CHECK (capacity BETWEEN 10 AND 2000),
    UNIQUE (name, address)
);

-- Клиенты
CREATE TABLE clients (
    client_id SERIAL PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    phone VARCHAR(12) NOT NULL UNIQUE CHECK (phone ~ '^\+7[0-9]{10}$'),
    email VARCHAR(100) UNIQUE CHECK (email ~* '^[a-z0-9._-]+@[a-z0-9.-]+\.[a-z]{2,}$'),
    company_name VARCHAR(100),
    registered_at DATE NOT NULL DEFAULT CURRENT_DATE
);

-- Сотрудники
CREATE TABLE employees (
    employee_id SERIAL PRIMARY KEY,
    full_name VARCHAR(100) NOT NULL,
    phone VARCHAR(12) NOT NULL UNIQUE CHECK (phone ~ '^\+7[0-9]{10}$'),
    position_id INTEGER NOT NULL REFERENCES positions (position_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    hire_date DATE NOT NULL,
    hourly_rate NUMERIC(8,2) NOT NULL CHECK (hourly_rate > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- Блюда меню
CREATE TABLE dishes (
    dish_id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    category_id INTEGER NOT NULL REFERENCES dish_categories (category_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    price NUMERIC(10,2) NOT NULL CHECK (price > 0),
    weight_g INTEGER NOT NULL CHECK (weight_g > 0),
    is_available BOOLEAN NOT NULL DEFAULT TRUE
);

-- Заказы
CREATE TABLE orders (
    order_id SERIAL PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES clients (client_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    manager_id INTEGER NOT NULL REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    event_type_id INTEGER NOT NULL REFERENCES event_types (event_type_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    venue_id INTEGER REFERENCES venues (venue_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    event_address VARCHAR(200),
    event_date DATE NOT NULL,
    guests_count INTEGER NOT NULL CHECK (guests_count BETWEEN 10 AND 1000),
    discount_percent NUMERIC(4,1) NOT NULL DEFAULT 0 CHECK (discount_percent BETWEEN 0 AND 30),
    status_id INTEGER NOT NULL DEFAULT 1 REFERENCES order_statuses (status_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    created_at TIMESTAMP NOT NULL DEFAULT now(),
    comment TEXT,
    -- нужна площадка или адрес клиента
    CHECK (venue_id IS NOT NULL OR event_address IS NOT NULL),
    -- заказ не позднее чем за 3 дня
    CHECK (event_date >= created_at::date + 3)
);

-- Состав заказа (M:N заказы и блюда)
CREATE TABLE order_items (
    order_id INTEGER NOT NULL REFERENCES orders (order_id) ON DELETE CASCADE ON UPDATE CASCADE,
    dish_id INTEGER NOT NULL REFERENCES dishes (dish_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(10,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, dish_id)
);

-- Персонал на мероприятии (M:N заказы и сотрудники)
CREATE TABLE order_staff (
    order_id INTEGER NOT NULL REFERENCES orders (order_id) ON DELETE CASCADE ON UPDATE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees (employee_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    hours NUMERIC(4,1) NOT NULL CHECK (hours BETWEEN 1 AND 16),
    PRIMARY KEY (order_id, employee_id)
);

-- Платежи
CREATE TABLE payments (
    payment_id SERIAL PRIMARY KEY,
    order_id INTEGER NOT NULL REFERENCES orders (order_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    method_id INTEGER NOT NULL REFERENCES payment_methods (method_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    paid_at TIMESTAMP NOT NULL DEFAULT now()
);

-- Журнал изменений заказов (заполняет триггер аудита)
CREATE TABLE audit_log (
    log_id BIGSERIAL PRIMARY KEY,
    table_name VARCHAR(50) NOT NULL,
    operation VARCHAR(10) NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    record_id INTEGER NOT NULL,
    old_data JSONB,
    new_data JSONB,
    changed_by VARCHAR(50) NOT NULL DEFAULT current_user,
    changed_at TIMESTAMP NOT NULL DEFAULT now()
);
