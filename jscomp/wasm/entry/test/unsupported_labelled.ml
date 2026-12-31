let labelled ~x ~y = (x * 100) + y
let result = labelled ~x:3 ~y:4
let pending = labelled ~x:5
let completed = pending ~y:6
