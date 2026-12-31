let f16 a01 a02 a03 a04 a05 a06 a07 a08 a09 a10 a11 a12 a13 a14 a15 a16 =
  a01 + a02 + a03 + a04 + a05 + a06 + a07 + a08 + a09 + a10 + a11 + a12 + a13 + a14 + a15 + a16

let prefix01 = let pending = f16 1 in pending 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16
let prefix02 = let pending = f16 1 2 in pending 3 4 5 6 7 8 9 10 11 12 13 14 15 16
let prefix03 = let pending = f16 1 2 3 in pending 4 5 6 7 8 9 10 11 12 13 14 15 16
let prefix04 = let pending = f16 1 2 3 4 in pending 5 6 7 8 9 10 11 12 13 14 15 16
let prefix05 = let pending = f16 1 2 3 4 5 in pending 6 7 8 9 10 11 12 13 14 15 16
let prefix06 = let pending = f16 1 2 3 4 5 6 in pending 7 8 9 10 11 12 13 14 15 16
let prefix07 = let pending = f16 1 2 3 4 5 6 7 in pending 8 9 10 11 12 13 14 15 16
let prefix08 = let pending = f16 1 2 3 4 5 6 7 8 in pending 9 10 11 12 13 14 15 16
let prefix09 = let pending = f16 1 2 3 4 5 6 7 8 9 in pending 10 11 12 13 14 15 16
let prefix10 = let pending = f16 1 2 3 4 5 6 7 8 9 10 in pending 11 12 13 14 15 16
let prefix11 = let pending = f16 1 2 3 4 5 6 7 8 9 10 11 in pending 12 13 14 15 16
let prefix12 = let pending = f16 1 2 3 4 5 6 7 8 9 10 11 12 in pending 13 14 15 16
let prefix13 = let pending = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 in pending 14 15 16
let prefix14 = let pending = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 in pending 15 16
let prefix15 = let pending = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 in pending 16
let full = f16 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16
