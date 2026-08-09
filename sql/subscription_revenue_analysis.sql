WITH monthly_revenue AS (
SELECT
	user_id,
	game_name,
	date_trunc('month', payment_date)::date AS payment_month,
	sum(revenue_amount_usd) AS revenue
FROM
	project.games_payments pgp
GROUP BY
	user_id,
	game_name,
	date_trunc('month', payment_date)::date),
payment_history AS (
SELECT
	user_id,
	game_name,
	payment_month,
	revenue,
	LAG(payment_month) OVER (PARTITION BY user_id,
	game_name
ORDER BY
	payment_month) AS prev_payment_month,
	LAG(revenue) OVER (PARTITION BY user_id,
	game_name
ORDER BY
	payment_month) AS prev_revenue,
	LEAD(payment_month) OVER(PARTITION BY user_id, game_name ORDER BY payment_month) AS next_payment_month,
	max(payment_month) OVER () AS max_payment_month
FROM
	monthly_revenue),
payment_status AS (
SELECT
	user_id,
	game_name,
	payment_month,
	prev_payment_month,
	next_payment_month,
	revenue,
	prev_revenue,
	CASE
		WHEN prev_payment_month IS NULL THEN 1
		ELSE 0
	END AS is_new_paid_user,
	CASE
		WHEN payment_month = prev_payment_month + INTERVAL '1 month' THEN 1
		ELSE 0
	END AS consecutive_payment,
	CASE
		WHEN prev_payment_month IS NULL THEN revenue
		ELSE 0
	END AS new_mrr,
	CASE
		WHEN payment_month < max_payment_month
		AND (
             next_payment_month IS NULL
		OR next_payment_month <> payment_month + INTERVAL '1 month'
         )
    THEN 1
		ELSE 0
	END AS is_churned_user,
	CASE
		WHEN prev_payment_month IS NOT NULL
		AND payment_month > prev_payment_month + INTERVAL '1 month'
    THEN 1
		ELSE 0
	END AS is_reactivated_user
FROM
	payment_history),
	mrr_changes AS(
SELECT
	user_id,
	game_name,
	payment_month,
	prev_payment_month,
	next_payment_month,
	revenue,
	prev_revenue,
    is_new_paid_user,
    new_mrr,
    is_churned_user,
    is_reactivated_user,
    CASE 
    WHEN is_churned_user = 1 
    THEN (payment_month + INTERVAL '1 month')::date
END AS churn_month,
CASE 
    WHEN is_churned_user = 1 
    THEN revenue 
    ELSE 0 
END AS churned_revenue,
CASE WHEN consecutive_payment = 1 AND revenue > prev_revenue THEN revenue - prev_revenue ELSE 0 END AS expansion_mrr,
CASE WHEN consecutive_payment = 1 AND revenue < prev_revenue THEN prev_revenue - revenue ELSE 0 END AS contraction_mrr,
CASE
    WHEN is_reactivated_user = 1 THEN revenue
    ELSE 0
END AS reactivation_mrr
FROM payment_status)
SELECT
    m.payment_month AS metric_month,
    'payment' AS event_type,
    m.user_id AS payment_user_id,
    NULL::text AS churned_user_id,
    m.game_name,
    m.revenue,
    m.prev_revenue,
    m.is_new_paid_user,
    m.new_mrr,
    0 AS is_churned_user,
    0 AS churned_revenue,
    m.expansion_mrr,
    m.contraction_mrr,
    m.is_reactivated_user,
    m.reactivation_mrr,
    g.language,
    g.has_older_device_model,
    g.age
FROM mrr_changes m
LEFT JOIN project.games_paid_users g
    ON m.user_id = g.user_id
    AND m.game_name = g.game_name
UNION ALL
SELECT
    m.churn_month AS metric_month,
    'churn' AS event_type,
    NULL::text AS payment_user_id,
    m.user_id AS churned_user_id,
    m.game_name,
    0 AS revenue,
    0 AS prev_revenue,
    0 AS is_new_paid_user,
    0 AS new_mrr,
    m.is_churned_user,
    m.churned_revenue,
    0 AS expansion_mrr,
    0 AS contraction_mrr,
    0 AS is_reactivated_user,
    0 AS reactivation_mrr,
    g.language,
    g.has_older_device_model,
    g.age
FROM mrr_changes m
LEFT JOIN project.games_paid_users g
    ON m.user_id = g.user_id
    AND m.game_name = g.game_name
WHERE m.churn_month IS NOT NULL;












