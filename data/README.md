# Data

This folder holds the raw CSVs (they are **not** committed — add them to `.gitignore`).

## Download

The dataset is the **Brazilian E-Commerce Public Dataset by Olist** on Kaggle:
`https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce`

Unzip the 9 CSV files directly into this folder:

```
olist_customers_dataset.csv
olist_orders_dataset.csv
olist_order_items_dataset.csv
olist_order_payments_dataset.csv
olist_order_reviews_dataset.csv
olist_products_dataset.csv
olist_sellers_dataset.csv
olist_geolocation_dataset.csv        (optional, not used here)
product_category_name_translation.csv
```

Then load with `psql` using the `\copy` commands at the bottom of `../sql/01_schema.sql`.
