/* Create table and insert csv file */



CREATE TABLE customers (
    customer_id UUID PRIMARY KEY,
    customer_unique_id UUID NOT NULL,
    customer_zip_code_prefix INTEGER NOT NULL,
    customer_city VARCHAR(50) NOT NULL,
    customer_state CHAR(2) NOT NULL CHECK (LENGTH(customer_state) = 2)
);

select * from customers



CREATE TABLE geolocation (
    geolocation_zip_code_prefix INTEGER NOT NULL,
    geolocation_lat DECIMAL(10,8) NOT NULL,
    geolocation_lng DECIMAL(11,8) NOT NULL,
    geolocation_city VARCHAR(50),
    geolocation_state CHAR(2)
    -- PRIMARY KEY (geolocation_zip_code_prefix, geolocation_lat, geolocation_lng)
);


select * from geolocation 


CREATE TABLE sellers (
    seller_id UUID PRIMARY KEY,
    seller_zip_code_prefix INTEGER NOT NULL,
    seller_city VARCHAR(50) NOT NULL,
    seller_state CHAR(2) NOT NULL
);



select * from sellers


CREATE TABLE products (
    product_id UUID PRIMARY KEY,
    product_category_name VARCHAR(50),
    product_name_length INTEGER,
    product_description_length INTEGER,
    product_photos_qty INTEGER,
    product_weight_g INTEGER,
    product_length_cm INTEGER,
    product_height_cm INTEGER,
    product_width_cm INTEGER
);

select * from products




CREATE TABLE product_category_translation (
    product_category_name VARCHAR(50) PRIMARY KEY,
    product_category_name_english VARCHAR(50) NOT NULL
);

select * from product_category_translation




CREATE TABLE orders (
    order_id UUID PRIMARY KEY,
    customer_id UUID NOT NULL REFERENCES customers(customer_id),
    order_status VARCHAR(20) NOT NULL
        CHECK (order_status IN (
            'delivered',
            'shipped',
            'invoiced',
            'processing',
            'created',
            'approved',
            'canceled',
            'unavailable'
        )),
    order_purchase_timestamp TIMESTAMP NOT NULL,
    order_approved_at TIMESTAMP,
    order_delivered_carrier_date TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);


select * from orders


CREATE TABLE order_items (
    order_id UUID NOT NULL REFERENCES orders(order_id),
    order_item_id INTEGER NOT NULL,
    product_id UUID NOT NULL REFERENCES products(product_id),
    seller_id UUID NOT NULL REFERENCES sellers(seller_id),
    shipping_limit_date TIMESTAMP NOT NULL,
    price DECIMAL(10,2) NOT NULL CHECK (price >= 0),
    freight_value DECIMAL(10,2) NOT NULL CHECK (freight_value >= 0),
    PRIMARY KEY (order_id, order_item_id)
);


select * from order_items


CREATE TABLE order_payments (
    order_id UUID NOT NULL REFERENCES orders(order_id),
    payment_sequential INTEGER NOT NULL,
    payment_type VARCHAR(20) NOT NULL
        CHECK (payment_type IN (
            'credit_card',
            'boleto',
            'voucher',
            'debit_card',
            'not_defined'
        )),
    payment_installments INTEGER DEFAULT 1,
    payment_value DECIMAL(10,2) NOT NULL CHECK (payment_value >= 0),
    PRIMARY KEY (order_id, payment_sequential)
);


copy order_payments
FROM 'D:/Tutedude/SQL-Assignment/order_payments_dataset.csv'
CSV HEADER;

select * from order_payments


CREATE TABLE order_reviews (
    review_id TEXT,
    order_id TEXT,
    review_score INTEGER,
    review_comment_title TEXT,
    review_comment_message TEXT,
    review_creation_date TEXT,
    review_answer_timestamp TEXT
);

copy order_reviews
FROM 'D:/Tutedude/SQL-Assignment/order_reviews_dataset.csv'
CSV HEADER;


select * from order_reviews











------------------------------------------------------------------------------------------------------------------------------







/* Write a SQL script to detect and remove duplicate customers while keeping the most recent
record */

-- Step 1: Rank customers by recency
WITH ranked_customers AS (
    SELECT 
        c.customer_id,
        c.customer_unique_id,
        ROW_NUMBER() OVER (
            PARTITION BY c.customer_unique_id
            ORDER BY c.customer_id DESC
        ) AS rn
    FROM customers c
)

-- Step 2: Delete duplicates only if the customer has NO orders
DELETE FROM customers
WHERE customer_id IN (
    SELECT rc.customer_id
    FROM ranked_customers rc
    LEFT JOIN orders o ON rc.customer_id = o.customer_id
    WHERE rc.rn > 1
      AND o.customer_id IS NULL
);

-- Step 3: Verify
SELECT customer_unique_id, COUNT(*) AS cnt
FROM customers
GROUP BY customer_unique_id
HAVING COUNT(*) > 1;




/* Create a comprehensive data dictionary documenting each table, column, data type, and
business meaning */



### customers
| Column | Type | Constraints | Business Meaning |
|--------|------|-------------|------------------|
| customer_id | UUID | PK | Unique identifier for customer session |
| customer_unique_id | UUID | NOT NULL | True customer identifier (same person can have multiple sessions) |
| customer_zip_code_prefix | INT | NOT NULL | First 5 digits of Brazilian ZIP code |
| customer_city | VARCHAR(50) | NOT NULL | Customer city |
| customer_state | CHAR(2) | NOT NULL | Brazilian state abbreviation (e.g., SP, RJ) |



									/* Part B: Data Manipulation & Retrieval */

									

/* Insert cleaned data using transactions - demonstrate COMMIT and ROLLBACK with error
scenarios */







/* Find customers who have the same email but different names/addresses (data quality red
flag) */

ROLLBACK;

SELECT 
    customer_unique_id,
    COUNT(DISTINCT customer_zip_code_prefix) as zip_count,
    COUNT(DISTINCT customer_city) as city_count,
    COUNT(DISTINCT customer_state) as state_count,
    ARRAY_AGG(DISTINCT customer_city) as cities
FROM customers
GROUP BY customer_unique_id
HAVING COUNT(DISTINCT customer_zip_code_prefix) > 1
   OR COUNT(DISTINCT customer_city) > 1
   OR COUNT(DISTINCT customer_state) > 1
LIMIT 10;


/* Identify orphan records: order_items that reference non-existent products or orders */

SELECT oi.order_id, oi.product_id
FROM order_items oi
LEFT JOIN products p ON oi.product_id = p.product_id
WHERE p.product_id IS NULL;

-- Orphan order_items (orders)
SELECT oi.order_id
FROM order_items oi
LEFT JOIN orders o ON oi.order_id = o.order_id
WHERE o.order_id IS NULL;


/* List customers who registered but never placed an order (conversion funnel leak analysis) */

SELECT c.*
FROM customers c
LEFT JOIN orders o ON c.customer_id = o.customer_id
WHERE o.order_id IS NULL;

/* Detect potential fraud: orders where payment_value != order total (sum of order_items) */

WITH order_totals AS (
    SELECT 
        order_id,
        SUM(price + freight_value) as calculated_total
    FROM order_items
    GROUP BY order_id
),
payment_totals AS (
    SELECT 
        order_id,
        SUM(payment_value) as paid_total
    FROM order_payments
    GROUP BY order_id
)
SELECT 
    ot.order_id,
    ot.calculated_total,
    pt.paid_total,
    ABS(ot.calculated_total - pt.paid_total) as difference,
    CASE 
        WHEN ABS(ot.calculated_total - pt.paid_total) > 1 THEN 'POTENTIAL_FRAUD'
        ELSE 'OK'
    END as status
FROM order_totals ot
JOIN payment_totals pt ON ot.order_id = pt.order_id
WHERE ABS(ot.calculated_total - pt.paid_total) > 1  -- Allow $1 tolerance for rounding
ORDER BY difference DESC;



                                               /* Part C: Complex Aggregations */

/* Calculate monthly revenue with Month-over-Month (MoM) growth percentage - handle first
month edge case */

WITH monthly_revenue AS (
    SELECT 
        DATE_TRUNC('month', order_purchase_timestamp) as month,
        SUM(oi.price + oi.freight_value) as revenue
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY DATE_TRUNC('month', order_purchase_timestamp)
)
SELECT 
    month,
    revenue,
    LAG(revenue) OVER (ORDER BY month) as prev_month_revenue,
    ROUND(
        100.0 * (revenue - LAG(revenue) OVER (ORDER BY month)) 
        / NULLIF(LAG(revenue) OVER (ORDER BY month), 0),
        2
    ) as mom_growth_pct
FROM monthly_revenue
ORDER BY month;


/* Find top 10 products by revenue in each category using RANK() or DENSE_RANK() */

WITH product_revenue AS (
    SELECT 
        p.product_id,
        p.product_category_name,
        SUM(oi.price) as total_revenue,
        DENSE_RANK() OVER (
            PARTITION BY p.product_category_name 
            ORDER BY SUM(oi.price) DESC
        ) as revenue_rank
    FROM products p
    JOIN order_items oi ON p.product_id = oi.product_id
    JOIN orders o ON oi.order_id = o.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY p.product_id, p.product_category_name
)
SELECT 
    pr.product_id,
    pct.product_category_name_english as category,
    pr.total_revenue,
    pr.revenue_rank
FROM product_revenue pr
LEFT JOIN product_category_translation pct 
    ON pr.product_category_name = pct.product_category_name
WHERE pr.revenue_rank <= 10
ORDER BY category, revenue_rank;


/* Calculate Customer Lifetime Value (CLV) = SUM(payment_value) per customer, categorize as Bronze/Silver/Gold */

SELECT 
    c.customer_id,
    c.customer_state,
    SUM(op.payment_value) as clv,
    CASE 
        WHEN SUM(op.payment_value) < 100 THEN 'Bronze'
        WHEN SUM(op.payment_value) < 500 THEN 'Silver'
        WHEN SUM(op.payment_value) < 1000 THEN 'Gold'
        ELSE 'Platinum'
    END as clv_segment,
    COUNT(DISTINCT o.order_id) as total_orders
FROM customers c
JOIN orders o ON c.customer_id = o.customer_id
JOIN order_payments op ON o.order_id = op.order_id
WHERE o.order_status = 'delivered'
GROUP BY c.customer_id, c.customer_state
ORDER BY clv DESC;


/* Create a sales report with daily, weekly, monthly subtotals using ROLLUP or CUBE */

SELECT 
    COALESCE(TO_CHAR(order_purchase_timestamp, 'YYYY-MM'), 'TOTAL') as month,
    COALESCE(TO_CHAR(order_purchase_timestamp, 'YYYY-MM-DD'), 'SUBTOTAL') as day,
    SUM(oi.price + oi.freight_value) as revenue
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
  AND order_purchase_timestamp >= CURRENT_DATE - INTERVAL '90 days'
GROUP BY ROLLUP (
    TO_CHAR(order_purchase_timestamp, 'YYYY-MM'),
    TO_CHAR(order_purchase_timestamp, 'YYYY-MM-DD')
)
ORDER BY GROUPING(TO_CHAR(order_purchase_timestamp, 'YYYY-MM')),
         GROUPING(TO_CHAR(order_purchase_timestamp, 'YYYY-MM-DD')),
         month,
         day;


/* Identify seasonal patterns: which product categories sell best in which months? */

WITH ranked_categories AS (
    SELECT 
        EXTRACT(MONTH FROM o.order_purchase_timestamp) AS month,
        pct.product_category_name_english AS category,
        SUM(oi.price) AS revenue,
        RANK() OVER (
            PARTITION BY EXTRACT(MONTH FROM o.order_purchase_timestamp)
            ORDER BY SUM(oi.price) DESC
        ) AS category_rank
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN products p ON oi.product_id = p.product_id
    LEFT JOIN product_category_translation pct 
        ON p.product_category_name = pct.product_category_name
    WHERE o.order_status = 'delivered'
      AND p.product_category_name IS NOT NULL
    GROUP BY EXTRACT(MONTH FROM o.order_purchase_timestamp), 
             pct.product_category_name_english
)
SELECT *
FROM ranked_categories
WHERE category_rank <= 3
ORDER BY month, category_rank;




											/* Part D: Mastering Joins */


/* Create a complete customer 360-degree view joining 5+ tables (customers, orders,order_items, products, reviews) */

SELECT 
    c.customer_id,
    c.customer_unique_id,
    c.customer_state,
    COUNT(DISTINCT o.order_id) AS total_orders,
    SUM(op.payment_value) AS lifetime_value,
    AVG(r.review_score) AS avg_review_score,
    STRING_AGG(DISTINCT pct.product_category_name_english, ', ') AS categories_purchased,
    MAX(o.order_purchase_timestamp) AS last_order_date
FROM customers c
LEFT JOIN orders o 
       ON c.customer_id = o.customer_id AND o.order_status = 'delivered'
LEFT JOIN order_items oi 
       ON o.order_id = oi.order_id
LEFT JOIN products p 
       ON oi.product_id = p.product_id
LEFT JOIN product_category_translation pct 
       ON p.product_category_name = pct.product_category_name
LEFT JOIN order_payments op 
       ON o.order_id = op.order_id
LEFT JOIN order_reviews r 
       ON o.order_id = r.order_id::uuid   -- <-- CAST added here
GROUP BY c.customer_id, c.customer_unique_id, c.customer_state
ORDER BY lifetime_value DESC
LIMIT 100;


/* Find customers who bought products from category 'electronics' but never from 'books' */

WITH electronics_buyers AS (
    SELECT DISTINCT c.customer_id
    FROM customers c
    JOIN orders o ON c.customer_id = o.customer_id
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN products p ON oi.product_id = p.product_id
    WHERE p.product_category_name = 'eletronicos'  -- Portuguese name
),
books_buyers AS (
    SELECT DISTINCT c.customer_id
    FROM customers c
    JOIN orders o ON c.customer_id = o.customer_id
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN products p ON oi.product_id = p.product_id
    WHERE p.product_category_name = 'livros'  -- Portuguese for books
)
SELECT eb.customer_id
FROM electronics_buyers eb
LEFT JOIN books_buyers bb ON eb.customer_id = bb.customer_id
WHERE bb.customer_id IS NULL;


/* List sellers and their best-selling product in each category they sell */

WITH seller_category_sales AS (
    SELECT 
        s.seller_id,
        s.seller_state,
        p.product_category_name,
        oi.product_id,
        SUM(oi.price) as revenue,
        RANK() OVER (
            PARTITION BY s.seller_id, p.product_category_name
            ORDER BY SUM(oi.price) DESC
        ) as sales_rank
    FROM sellers s
    JOIN order_items oi ON s.seller_id = oi.seller_id
    JOIN products p ON oi.product_id = p.product_id
    JOIN orders o ON oi.order_id = o.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY s.seller_id, s.seller_state, p.product_category_name, oi.product_id
)
SELECT 
    scs.seller_id,
    scs.seller_state,
    pct.product_category_name_english as category,
    scs.product_id,
    scs.revenue
FROM seller_category_sales scs
LEFT JOIN product_category_translation pct 
    ON scs.product_category_name = pct.product_category_name
WHERE scs.sales_rank = 1
ORDER BY scs.seller_state, category;


/* Identify products frequently bought together (market basket analysis using self-join) */

SELECT 
    p1.product_id as product_a,
    p2.product_id as product_b,
    COUNT(*) as co_purchase_count,
    STRING_AGG(DISTINCT pct1.product_category_name_english, ', ') as category_a,
    STRING_AGG(DISTINCT pct2.product_category_name_english, ', ') as category_b
FROM order_items oi1
JOIN order_items oi2 
    ON oi1.order_id = oi2.order_id 
    AND oi1.product_id < oi2.product_id  -- Avoid duplicates & self-joins
JOIN products p1 ON oi1.product_id = p1.product_id
JOIN products p2 ON oi2.product_id = p2.product_id
LEFT JOIN product_category_translation pct1 ON p1.product_category_name = pct1.product_category_name
LEFT JOIN product_category_translation pct2 ON p2.product_category_name = pct2.product_category_name
GROUP BY p1.product_id, p2.product_id
HAVING COUNT(*) >= 50  -- Minimum co-purchase threshold
ORDER BY co_purchase_count DESC
LIMIT 20;


/* Find orders with shipping delays: expected_delivery_date < actual_delivery_date, show
customer and seller info */

SELECT 
    o.order_id,
    c.customer_state,
    s.seller_state,
    o.order_purchase_timestamp,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,
    DATE_PART('day', o.order_delivered_customer_date - o.order_estimated_delivery_date) as delay_days,
    oi.price + oi.freight_value as order_value
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN order_items oi ON o.order_id = oi.order_id
JOIN sellers s ON oi.seller_id = s.seller_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date > o.order_estimated_delivery_date
  AND o.order_delivered_customer_date IS NOT NULL
ORDER BY delay_days DESC
LIMIT 50;





											/* Part E: Subqueries & CTEs */


/* Find customers who spent more than the average customer in their state (correlated
subquery) */

SELECT 
    c.customer_id,
    c.customer_state,
    SUM(op.payment_value) as customer_spend,
    state_avg.avg_spend as state_avg_spend
FROM customers c
JOIN orders o ON c.customer_id = o.customer_id
JOIN order_payments op ON o.order_id = op.order_id
JOIN (
    SELECT 
        c2.customer_state,
        AVG(total_spend) as avg_spend
    FROM customers c2
    JOIN (
        SELECT 
            o2.customer_id,
            SUM(op2.payment_value) as total_spend
        FROM orders o2
        JOIN order_payments op2 ON o2.order_id = op2.order_id
        WHERE o2.order_status = 'delivered'
        GROUP BY o2.customer_id
    ) cust_spend ON c2.customer_id = cust_spend.customer_id
    GROUP BY c2.customer_state
) state_avg ON c.customer_state = state_avg.customer_state
WHERE o.order_status = 'delivered'
GROUP BY c.customer_id, c.customer_state, state_avg.avg_spend
HAVING SUM(op.payment_value) > state_avg.avg_spend
ORDER BY customer_spend DESC;


/* Get the 2nd highest revenue-generating product in each category (ranking with subquery)*/

WITH category_product_rank AS (
    SELECT 
        p.product_category_name,
        p.product_id,
        SUM(oi.price) as revenue,
        DENSE_RANK() OVER (
            PARTITION BY p.product_category_name 
            ORDER BY SUM(oi.price) DESC
        ) as revenue_rank
    FROM products p
    JOIN order_items oi ON p.product_id = oi.product_id
    JOIN orders o ON oi.order_id = o.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY p.product_category_name, p.product_id
)
SELECT 
    cpr.product_category_name,
    pct.product_category_name_english,
    cpr.product_id,
    cpr.revenue
FROM category_product_rank cpr
LEFT JOIN product_category_translation pct 
    ON cpr.product_category_name = pct.product_category_name
WHERE cpr.revenue_rank = 2
ORDER BY cpr.revenue DESC;


/* Using recursive CTE, create a product category hierarchy (if categories have parent-child
relationships) */




/* Find customers who made purchases in 3+ consecutive months using CTE with window functions */


WITH customer_months AS (
    SELECT DISTINCT
        c.customer_id,
        DATE_TRUNC('month', o.order_purchase_timestamp) as purchase_month
    FROM customers c
    JOIN orders o ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered'
),
consecutive_check AS (
    SELECT 
        customer_id,
        purchase_month,
        LAG(purchase_month, 2) OVER (
            PARTITION BY customer_id 
            ORDER BY purchase_month
        ) as prev_prev_month
    FROM customer_months
)
SELECT DISTINCT customer_id
FROM consecutive_check
WHERE purchase_month = prev_prev_month + INTERVAL '2 months'
  AND EXISTS (
      SELECT 1 FROM customer_months cm2
      WHERE cm2.customer_id = consecutive_check.customer_id
        AND cm2.purchase_month = consecutive_check.purchase_month - INTERVAL '1 month'
  );





											/* Part F: Advanced Window Functions */


/* Calculate 7-day moving average of daily order count */

WITH daily_orders AS (
    SELECT 
        DATE(order_purchase_timestamp) as order_date,
        COUNT(*) as order_count
    FROM orders
    WHERE order_status = 'delivered'
    GROUP BY DATE(order_purchase_timestamp)
)
SELECT 
    order_date,
    order_count,
    ROUND(
        AVG(order_count) OVER (
            ORDER BY order_date 
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ),
        2
    ) as moving_avg_7d
FROM daily_orders
ORDER BY order_date DESC
LIMIT 30;


/* For each customer, find the gap (in days) between consecutive orders using LAG() */

SELECT 
    customer_id,
    order_id,
    order_purchase_timestamp,
    prev_order_timestamp,
    EXTRACT(DAY FROM (order_purchase_timestamp - prev_order_timestamp)) as days_between_orders
FROM (
    SELECT 
        o.customer_id,
        o.order_id,
        o.order_purchase_timestamp,
        LAG(o.order_purchase_timestamp) OVER (
            PARTITION BY o.customer_id 
            ORDER BY o.order_purchase_timestamp
        ) as prev_order_timestamp
    FROM orders o
    WHERE o.order_status = 'delivered'
) sub
WHERE prev_order_timestamp IS NOT NULL
ORDER BY days_between_orders DESC
LIMIT 50;


/* Rank sellers by revenue within each state, show only top 3 per state */

WITH seller_revenue AS (
    SELECT 
        s.seller_id,
        s.seller_state,
        SUM(oi.price) as total_revenue,
        RANK() OVER (
            PARTITION BY s.seller_state 
            ORDER BY SUM(oi.price) DESC
        ) as state_rank
    FROM sellers s
    JOIN order_items oi ON s.seller_id = oi.seller_id
    JOIN orders o ON oi.order_id = o.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY s.seller_id, s.seller_state
)
SELECT 
    seller_id,
    seller_state,
    total_revenue,
    state_rank
FROM seller_revenue
WHERE state_rank <= 3
ORDER BY seller_state, state_rank;


/* Calculate running total of revenue by date with percentage of grand total */

WITH daily_revenue AS (
    SELECT 
        DATE(order_purchase_timestamp) as order_date,
        SUM(oi.price + oi.freight_value) as daily_revenue
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY DATE(order_purchase_timestamp)
),
running_totals AS (
    SELECT 
        order_date,
        daily_revenue,
        SUM(daily_revenue) OVER (ORDER BY order_date) as running_total,
        SUM(daily_revenue) OVER () as grand_total
    FROM daily_revenue
)
SELECT 
    order_date,
    daily_revenue,
    running_total,
    ROUND(100.0 * running_total / grand_total, 2) as pct_of_grand_total
FROM running_totals
ORDER BY order_date DESC
LIMIT 30;





											/* Part G: Stored Procedures & Optimization */


/* 
Create a stored procedure to calculate dynamic discount based on rules:
- New customer (first order): 15% off
- Order value > $500: 10% off
- Loyal customer (5+ previous orders): 5% off
- Apply maximum one discount per order
*/


CREATE OR REPLACE FUNCTION calculate_order_discount(
    p_order_id UUID
) RETURNS TABLE (
    order_id UUID,
    original_value DECIMAL(10,2),
    discount_type TEXT,
    discount_pct DECIMAL(5,2),
    discounted_value DECIMAL(10,2)
) AS $$
DECLARE
    v_customer_id UUID;
    v_order_value DECIMAL(10,2);
    v_order_count INT;
    v_is_first_order BOOLEAN;
    v_discount_type TEXT := 'none';
    v_discount_pct DECIMAL(5,2) := 0;
BEGIN
    -- Get order value and customer
    SELECT 
        o.customer_id,
        SUM(oi.price + oi.freight_value)
    INTO v_customer_id, v_order_value
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_id = p_order_id
    GROUP BY o.customer_id;
    
    -- Check if first order
    SELECT COUNT(*) = 1
    INTO v_is_first_order
    FROM orders
    WHERE customer_id = v_customer_id
      AND order_status = 'delivered';
    
    -- Get previous order count (excluding current)
    SELECT COUNT(*)
    INTO v_order_count
    FROM orders
    WHERE customer_id = v_customer_id
      AND order_status = 'delivered'
      AND order_id != p_order_id;
    
    -- Apply discount rules (max one discount)
    IF v_is_first_order THEN
        v_discount_type := 'first_order';
        v_discount_pct := 15.0;
    ELSIF v_order_value > 500 THEN
        v_discount_type := 'high_value';
        v_discount_pct := 10.0;
    ELSIF v_order_count >= 5 THEN
        v_discount_type := 'loyal_customer';
        v_discount_pct := 5.0;
    END IF;
    
    RETURN QUERY
    SELECT 
        p_order_id,
        v_order_value,
        v_discount_type,
        v_discount_pct,
        v_order_value * (1 - v_discount_pct/100);
END;
$$ LANGUAGE plpgsql;


/* Identify 3 slowest queries using EXPLAIN ANALYZE, optimize with appropriate indexes (B-
tree, Hash), show before/after execution time */


Query 1: Monthly Revenue Aggregation (Before)
EXPLAIN ANALYZE
SELECT DATE_TRUNC('month', order_purchase_timestamp), SUM(price)
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
GROUP BY 1;




CREATE INDEX CONCURRENTLY idx_orders_purchase_ts ON orders(order_purchase_timestamp);
CREATE INDEX CONCURRENTLY idx_order_items_order_id ON order_items(order_id);





-- Query 2: Customer CLV Calculation (Before)


EXPLAIN ANALYZE
SELECT c.customer_id, SUM(op.payment_value)
FROM customers c
JOIN orders o ON c.customer_id = o.customer_id
JOIN order_payments op ON o.order_id = op.order_id
GROUP BY c.customer_id;



CREATE INDEX CONCURRENTLY idx_order_payments_covering 
ON order_payments(order_id, payment_value);




-- Query 3: Product Category Ranking (Before)


EXPLAIN ANALYZE
SELECT p.product_category_name, SUM(oi.price)
FROM products p
JOIN order_items oi ON p.product_id = oi.product_id
GROUP BY p.product_category_name;



CREATE INDEX CONCURRENTLY idx_order_items_product_category 
ON order_items(product_id) 
INCLUDE (price);

