-- Hapus tabel lama kalau sudah ada (biar fresh)
DROP TABLE IF EXISTS returns;
DROP TABLE IF EXISTS territories;
DROP TABLE IF EXISTS calendar;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS sales;

-- Membuat Tabel Fact+Dim
-- 1. Tabel Sales
CREATE TABLE sales (
    OrderID VARCHAR(50) PRIMARY KEY,
    OrderDate DATE,
    ProductKey INT,
    CustomerKey INT,
    TerritoryKey INT,
    OrderQuantity INT,
    SalesAmount DECIMAL(18, 2),
    TotalCost DECIMAL(18, 2),
    Profit DECIMAL(18, 2)
);

-- 2. Tabel Products
CREATE TABLE products (
    ProductKey INT PRIMARY KEY,
    ProductName VARCHAR(255),
    Category VARCHAR(100),
    SubCategory VARCHAR(100),
    Price DECIMAL(18, 2),
    Cost DECIMAL(18, 2),
    Color VARCHAR(50)
);

-- 3. Tabel Customers
CREATE TABLE customers (
    CustomerKey INT PRIMARY KEY,
    FirstName VARCHAR(100),
    LastName VARCHAR(100),
    Gender VARCHAR(10),
    AnnualIncome DECIMAL(18, 2),
    City VARCHAR(100),
    Country VARCHAR(100),
    BirthDate DATE
);

-- 4. Tabel Calendar
CREATE TABLE calendar (
    Date DATE PRIMARY KEY,
    Day INT,
    Month INT,
    MonthName VARCHAR(20),
    Quarter INT,
    Year INT,
    DayOfWeek VARCHAR(20)
);

-- 5. Tabel Territories
CREATE TABLE territories (
    TerritoryKey INT PRIMARY KEY,
    Region VARCHAR(100),
    Country VARCHAR(100),
    Continent VARCHAR(100),
    Latitude DECIMAL(10, 8),
    Longitude DECIMAL(11, 8)
);

-- 6. Tabel Returns
CREATE TABLE returns (
    ReturnID VARCHAR(50) PRIMARY KEY,
    ReturnDate DATE,
    ProductKey INT,
    ReturnQuantity INT
);

);


ALTER TABLE calendar ALTER COLUMN Quarter TYPE VARCHAR(10);

-----------------------------
--DATA CLEANING
-- Bersihkan Produk
-- 1. Cleaning Tabel Sales (Handle Qty & Profit)
SELECT 
    OrderID,
    OrderDate,
    ProductKey,
    CustomerKey,
    TerritoryKey,
    CASE WHEN OrderQuantity <= 0 THEN 1 ELSE OrderQuantity END AS OrderQuantity,
    SalesAmount,
    TotalCost,
    (SalesAmount - TotalCost) AS Profit
FROM sales
WHERE SalesAmount > 0;

-- 2. Cleaning Tabel Products (Trim & Handle NULL)
SELECT 
    ProductKey, 
    TRIM(ProductName) AS ProductName, 
    Category, 
    SubCategory, 
    COALESCE(Color, 'N/A') AS Color,
    Price,
    Cost
FROM products;

-- 3. Cleaning Tabel Customers (Standardize Gender & Name)
SELECT 
    CustomerKey, 
    TRIM(FirstName) AS FirstName, 
    TRIM(LastName) AS LastName, 
    UPPER(LEFT(Gender, 1)) AS Gender, 
    COALESCE(AnnualIncome, 0) AS AnnualIncome, 
    City, 
    Country
FROM customers;

-- 4. Cleaning Tabel Calendar (Fix Quarter Format)
SELECT 
    Date, 
    MonthName, 
    CASE 
        WHEN CAST(Quarter AS VARCHAR) NOT LIKE 'Q%' THEN CONCAT('Q', CAST(Quarter AS VARCHAR))
        ELSE CAST(Quarter AS VARCHAR)
    END AS Quarter,
    Year,
    DayOfWeek
FROM calendar;

-- 5. Cleaning Tabel Territories
SELECT 
    TerritoryKey, 
    Region, 
    Country, 
    Continent
FROM territories;

-- 6. Cleaning Tabel Returns (Aggregating Returns)
SELECT 
    ProductKey, 
    SUM(ReturnQuantity) AS TotalReturnQty
FROM returns
GROUP BY ProductKey;


------------------------------
--ANALISIS BUSINESS QUESTION
--1. Product Priority (Revenue&Volume)
SELECT 
    p.productname, 
    p.category,
    SUM(s.orderquantity) AS totalvolume, 
    SUM(s.salesamount) AS totalrevenue,
    SUM(s.profit) AS totalprofit
FROM sales s
JOIN products p 
    ON s.productkey = p.productkey
GROUP BY p.productname, p.category
ORDER BY totalrevenue DESC;


--2. Optime Launch Time (Seasonal & Daily)
--month
SELECT 
    cal.year, 
    cal.monthname, 
    SUM(s.salesamount) AS monthly_revenue,
    SUM(s.orderquantity) AS monthly_orderquantity,
    RANK() OVER(PARTITION BY cal.year ORDER BY SUM(s.salesamount) DESC) AS month_rank
FROM sales s
JOIN calendar cal 
    ON s.orderdate = cal.date
GROUP BY cal.year, cal.monthname
ORDER BY cal.year DESC, month_rank ASC;

--day
SELECT 
    cal.dayofweek, 
    SUM(s.salesamount) AS daily_revenue,
    SUM(s.orderquantity) AS daily_orderquantity,
    RANK() OVER(ORDER BY SUM(s.salesamount) DESC) AS day_rank
FROM sales s
JOIN calendar cal 
    ON s.orderdate = cal.date
GROUP BY cal.dayofweek
ORDER BY day_rank ASC;


--3. Return Risk
WITH return_summary AS (
    SELECT 
        r.productkey,
        COUNT(r.returnid) AS total_returned,
        SUM(r.returnquantity) AS qty_returned
    FROM returns r
    GROUP BY r.productkey
),
sales_summary AS (
    SELECT 
        s.productkey,
        SUM(s.orderquantity) AS total_sold,
        SUM(s.salesamount) AS total_revenue
    FROM sales s
    GROUP BY s.productkey
)
SELECT 
    p.category,
    SUM(ss.total_sold) AS total_sold,
    SUM(rs.qty_returned) AS total_returned,
    ROUND(SUM(rs.qty_returned) * 1.0 / NULLIF(SUM(ss.total_sold),0), 4) AS return_rate,
    SUM(rs.qty_returned * p.price) AS return_value
FROM products p
LEFT JOIN sales_summary ss ON p.productkey = ss.productkey
LEFT JOIN return_summary rs ON p.productkey = rs.productkey
GROUP BY p.category
ORDER BY return_rate DESC;

--4. Segmentasi regional prioritas iklan
SELECT 
    t.region,
    t.country,
    SUM(s.salesamount) AS total_revenue,
    SUM(s.orderquantity) AS total_volume,
    ROUND(SUM(s.salesamount) * 1.0 / COUNT(DISTINCT s.customerkey), 2) AS avg_spending_per_customer
FROM sales s
JOIN territories t ON s.territorykey = t.territorykey
GROUP BY t.region, t.country
ORDER BY total_revenue DESC;

--5. Demografi behaviour
SELECT 
    c.gender,
    SUM(s.salesamount) AS total_revenue
FROM sales s
JOIN customers c ON s.customerkey = c.customerkey
GROUP BY c.gender
ORDER BY total_revenue DESC;

--6. Top 10% early access hot deals
WITH customer_spending AS (
    SELECT 
        c.customerkey,
        c.firstname,
        c.lastname,
        SUM(s.salesamount) AS total_spent,
        PERCENT_RANK() OVER(ORDER BY SUM(s.salesamount) DESC) AS spend_percentile
    FROM sales s
    JOIN customers c ON s.customerkey = c.customerkey
    GROUP BY c.customerkey, c.firstname, c.lastname
)
SELECT *
FROM customer_spending
WHERE spend_percentile <= 0.10
ORDER BY total_spent DESC;

