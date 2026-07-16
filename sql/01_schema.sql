-- ============================================================
-- 01_schema.sql
-- Olist Brazilian E-commerce — table definitions (PostgreSQL)
-- ============================================================
-- Dataset: "Brazilian E-Commerce Public Dataset by Olist" (Kaggle)
-- 8 relational tables + 1 category translation table.
--
-- IMPORTANT DATA-MODEL NOTE (this is the detail that separates
-- a good submission from a broken one):
--   * customer_id        -> unique PER ORDER (order-scoped key)
--   * customer_unique_id -> identifies the actual PERSON across orders
-- Retention / churn analysis MUST be built on customer_unique_id.
-- Building it on customer_id gives ~0 repeat customers and is the
-- single most common mistake people make with this dataset.
-- ============================================================

DROP TABLE IF EXISTS order_reviews, order_payments, order_items,
    orders, products, sellers, customers, category_translation CASCADE;

-- ---------- Customers ----------
CREATE TABLE customers (
    customer_id              TEXT PRIMARY KEY,   -- one row per order
    customer_unique_id       TEXT NOT NULL,      -- the real person
    customer_zip_code_prefix TEXT,
    customer_city            TEXT,
    customer_state           TEXT
);

-- ---------- Orders ----------
CREATE TABLE orders (
    order_id                       TEXT PRIMARY KEY,
    customer_id                    TEXT REFERENCES customers(customer_id),
    order_status                   TEXT,
    order_purchase_timestamp       TIMESTAMP,
    order_approved_at              TIMESTAMP,
    order_delivered_carrier_date   TIMESTAMP,
    order_delivered_customer_date  TIMESTAMP,
    order_estimated_delivery_date  TIMESTAMP
);

-- ---------- Order items ----------
CREATE TABLE order_items (
    order_id           TEXT REFERENCES orders(order_id),
    order_item_id      INT,
    product_id         TEXT,
    seller_id          TEXT,
    shipping_limit_date TIMESTAMP,
    price              NUMERIC(10,2),
    freight_value      NUMERIC(10,2),
    PRIMARY KEY (order_id, order_item_id)
);

-- ---------- Payments ----------
CREATE TABLE order_payments (
    order_id             TEXT REFERENCES orders(order_id),
    payment_sequential   INT,
    payment_type         TEXT,
    payment_installments INT,
    payment_value        NUMERIC(10,2),
    PRIMARY KEY (order_id, payment_sequential)
);

-- ---------- Reviews ----------
CREATE TABLE order_reviews (
    review_id               TEXT,
    order_id                TEXT,
    review_score            INT,
    review_comment_title    TEXT,
    review_comment_message  TEXT,
    review_creation_date    TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);

-- ---------- Products ----------
CREATE TABLE products (
    product_id                 TEXT PRIMARY KEY,
    product_category_name      TEXT,
    product_name_lenght        INT,
    product_description_lenght INT,
    product_photos_qty         INT,
    product_weight_g           INT,
    product_length_cm          INT,
    product_height_cm          INT,
    product_width_cm           INT
);

-- ---------- Sellers ----------
CREATE TABLE sellers (
    seller_id              TEXT PRIMARY KEY,
    seller_zip_code_prefix TEXT,
    seller_city            TEXT,
    seller_state           TEXT
);

-- ---------- Category translation (pt -> en) ----------
CREATE TABLE category_translation (
    product_category_name         TEXT PRIMARY KEY,
    product_category_name_english TEXT
);

-- ============================================================
-- LOADING THE DATA (run in psql from the folder with the CSVs)
-- ------------------------------------------------------------
-- \copy customers            FROM 'olist_customers_dataset.csv'            CSV HEADER
-- \copy orders               FROM 'olist_orders_dataset.csv'               CSV HEADER
-- \copy order_items          FROM 'olist_order_items_dataset.csv'          CSV HEADER
-- \copy order_payments       FROM 'olist_order_payments_dataset.csv'       CSV HEADER
-- \copy order_reviews        FROM 'olist_order_reviews_dataset.csv'        CSV HEADER
-- \copy products             FROM 'olist_products_dataset.csv'             CSV HEADER
-- \copy sellers              FROM 'olist_sellers_dataset.csv'              CSV HEADER
-- \copy category_translation FROM 'product_category_name_translation.csv'  CSV HEADER
--
-- Helpful indexes for the analysis queries:
CREATE INDEX idx_orders_customer   ON orders(customer_id);
CREATE INDEX idx_orders_purchase   ON orders(order_purchase_timestamp);
CREATE INDEX idx_orders_status     ON orders(order_status);
CREATE INDEX idx_items_order       ON order_items(order_id);
CREATE INDEX idx_payments_order    ON order_payments(order_id);
CREATE INDEX idx_customers_unique  ON customers(customer_unique_id);
