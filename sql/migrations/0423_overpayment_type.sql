-- 0423_overpayment_type
--
-- RUNS ON: both
-- WHAT:    Adds 'overpayment' to the reservation_transaction_type enum.
-- WHY:     PostgreSQL requires a new enum value to be committed in its own transaction before CHECK constraints and
--          trigger predicates in 0424_overpayment_on_reservation can reference it (SQLSTATE 55P04).
-- SAFE:    Adds an enum value only; no existing rows or functions change.
-- MATCHES: sql/tables/reservation_transaction.sql

ALTER TYPE public.reservation_transaction_type ADD VALUE IF NOT EXISTS 'overpayment';
