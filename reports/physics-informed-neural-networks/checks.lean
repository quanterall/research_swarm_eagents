-- Written by research-swarm-eagents. Checked with Lean 4 and Mathlib (github.com/quanterall/erlang-lean4).
import Mathlib

theorem check_1 : ¬ (|(((1442 : ℚ) / 5) / ((387 : ℚ) / 10)) - ((37 : ℚ) / 5)| ≤ ((1 : ℚ) / 20)) := by
  norm_num [abs_le]

theorem check_2 : |((1000 : ℚ) / ((10 : ℚ) * (60 : ℚ))) - ((167 : ℚ) / 100)| ≤ ((1 : ℚ) / 200) := by
  norm_num [abs_le]

theorem check_3 : |(((1 : ℚ) / 16) / ((1 : ℚ) / 40000)) - (2500 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_4 : |((5 : ℚ) / ((1 : ℚ) / 2)) - (10 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_5 : |(((1 : ℚ) / 1000) / ((1 : ℚ) / 10000)) - (10 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_6 : |(((67 : ℚ) / 100000) / ((67 : ℚ) / 1000)) - ((1 : ℚ) / 100)| ≤ ((1 : ℚ) / 200) := by
  norm_num [abs_le]

theorem check_7 : |((10 : ℚ) / (100 : ℚ)) - ((1 : ℚ) / 10)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_8 : |(((100 : ℚ) * (200 : ℚ)) / (200 : ℚ)) - (100 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_9 : |(((1 : ℚ) / 2) / (1 : ℚ)) - ((1 : ℚ) / 2)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_10 : |((((2 : ℚ) / 5) / (8 : ℚ)) * (100 : ℚ)) - (5 : ℚ)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_11 : |((5 : ℚ) * (15000 : ℚ)) - (75000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_12 : |((6 : ℚ) * (15000 : ℚ)) - (90000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_13 : |((40000 : ℚ) + ((4 : ℚ) * (20000 : ℚ))) - (120000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_14 : ¬ (|((20 : ℚ) - (((17 : ℚ) / (20 : ℚ)) * (100 : ℚ))) - (15 : ℚ)| ≤ ((1 : ℚ) / 2)) := by
  norm_num [abs_le]

theorem check_15 : |((700 : ℚ) / (70 : ℚ)) - (10 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_16 : |((10 : ℚ) ^ 3) - (1000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_17 : |(((1 : ℚ) / 10000) / ((1 : ℚ) / 1000)) - ((1 : ℚ) / 10)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_18 : |(((1 : ℚ) / 100) / ((1 : ℚ) / 100000)) - (1000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_19 : |(((169 : ℚ) / 100) - ((73 : ℚ) / 100)) - ((24 : ℚ) / 25)| ≤ ((1 : ℚ) / 200) := by
  norm_num [abs_le]

theorem check_20 : |((((2751 : ℚ) - (771 : ℚ)) / (2751 : ℚ)) * (100 : ℚ)) - (72 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_21 : |((((8003 : ℚ) - (923 : ℚ)) / (8003 : ℚ)) * (100 : ℚ)) - (88 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_22 : |((((2751 : ℚ) - (796 : ℚ)) / (2751 : ℚ)) * (100 : ℚ)) - ((711 : ℚ) / 10)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_23 : |((((2751 : ℚ) - (771 : ℚ)) / (2751 : ℚ)) * (100 : ℚ)) - (72 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_24 : |((((7901 : ℚ) - (821 : ℚ)) / (7901 : ℚ)) * (100 : ℚ)) - ((448 : ℚ) / 5)| ≤ ((1 : ℚ) / 20) := by
  norm_num [abs_le]

theorem check_25 : |(((((631 : ℚ) / 50) - ((227 : ℚ) / 50)) / ((631 : ℚ) / 50)) * (100 : ℚ)) - (64 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_26 : |(((1 : ℚ) / 100) / ((1 : ℚ) / 10000)) - (100 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_27 : |(((1 : ℚ) / 10) / ((1 : ℚ) / 100000)) - (10000 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_28 : |(((1 : ℚ) / 10) / ((1 : ℚ) / 100)) - (10 : ℚ)| ≤ ((1 : ℚ) / 2) := by
  norm_num [abs_le]

theorem check_29 : |(((22839 : ℚ) / 1000000) / ((1201 : ℚ) / 100000)) - ((19 : ℚ) / 10)| ≤ ((1 : ℚ) / 200) := by
  norm_num [abs_le]

theorem check_30 : ¬ (|(((((263 : ℚ) / 5000) - ((479 : ℚ) / 10000)) / ((263 : ℚ) / 5000)) * (100 : ℚ)) - (9 : ℚ)| ≤ ((1 : ℚ) / 20)) := by
  norm_num [abs_le]

