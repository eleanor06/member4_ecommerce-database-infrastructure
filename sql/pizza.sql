CREATE TABLE public.customer (
    customer_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name varchar(100) NOT NULL,
    email varchar(150) NOT NULL UNIQUE,
    phone varchar(20),
    password_hash varchar(255) NOT NULL
);

CREATE TABLE public.pizza (
    pizza_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name varchar(100) NOT NULL,
    description text,
    price numeric(10,2) NOT NULL CHECK (price > 0),
    stock_quantity integer NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
    available boolean DEFAULT true
);

CREATE TABLE public.cart (
    cart_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id integer NOT NULL UNIQUE REFERENCES public.customer(customer_id),
    created_at timestamp DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE public.orders (
    order_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id integer NOT NULL REFERENCES public.customer(customer_id),
    order_date timestamp DEFAULT CURRENT_TIMESTAMP,
    total_amount numeric(10,2) NOT NULL DEFAULT 0,
    status varchar(30) DEFAULT 'Pending'
);

CREATE TABLE public.cartitem (
    cart_item_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cart_id integer NOT NULL REFERENCES public.cart(cart_id),
    pizza_id integer NOT NULL REFERENCES public.pizza(pizza_id),
    quantity integer NOT NULL CHECK (quantity > 0),
    UNIQUE (cart_id, pizza_id)
);

CREATE TABLE public.orderitem (
    order_item_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id integer NOT NULL REFERENCES public.orders(order_id),
    pizza_id integer NOT NULL REFERENCES public.pizza(pizza_id),
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(10,2) NOT NULL CHECK (unit_price > 0)
);

INSERT INTO public.pizza
(pizza_id, name, description, price, stock_quantity, available)
OVERRIDING SYSTEM VALUE
VALUES
(1, 'Margherita', 'Tomato sauce, mozzarella and fresh basil', 800.00, 30, true),
(2, 'Marinara', 'Tomato sauce, garlic and oregano', 700.00, 25, true),
(3, 'Four Cheeses', 'Mozzarella, cheddar, parmesan and blue cheese', 1100.00, 20, true),
(4, 'Pepperoni', 'Tomato sauce, mozzarella and pepperoni', 1000.00, 30, true),
(5, 'Vegetarian', 'Mushrooms, peppers, onions and olives', 900.00, 25, true),
(6, 'Funghi', 'Mushrooms, mozzarella and tomato sauce', 850.00, 20, true),
(7, 'Hawaiian', 'Chicken, pineapple and mozzarella', 1000.00, 20, true),
(8, 'Chicken BBQ', 'Chicken, barbecue sauce, mozzarella and onions', 1100.00, 25, true),
(9, 'Buffalo Chicken', 'Chicken, spicy buffalo sauce and mozzarella', 1100.00, 20, true),
(10, 'Meat Lovers', 'Beef, chicken, pepperoni and mozzarella', 1300.00, 20, true),
(11, 'Mexican', 'Spicy beef, peppers, onions and jalapenos', 1200.00, 25, true),
(12, 'Tuna', 'Tuna, olives, onions and mozzarella', 1000.00, 20, true),
(13, 'Seafood', 'Shrimp, tuna, seafood and mozzarella', 1400.00, 15, true),
(14, 'Neapolitan', 'Tomato, mozzarella, basil and olive oil', 950.00, 20, true),
(15, 'Pesto Chicken', 'Chicken, pesto sauce and mozzarella', 1150.00, 20, true),
(16, 'Supreme', 'Beef, mushrooms, peppers, onions and olives', 1300.00, 25, true),
(17, 'Spinach and Feta', 'Spinach, feta cheese and mozzarella', 1000.00, 15, true),
(18, 'Algerian Special', 'Spicy minced meat, peppers, onions and olives', 1200.00, 30, true);

SELECT setval(pg_get_serial_sequence('public.pizza', 'pizza_id'), 18, true);
