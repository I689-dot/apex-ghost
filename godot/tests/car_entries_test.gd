extends Node
## Every car the player can pick has what the game needs of it (the audit, A-SCALE-2): an invented name and maker
## (CarsDb.BRAND_FREE: without one a new car shows its real brand, against the brand-free rule) and a garage rarity
## (Garage.CARS: without one it is silently "common"). Run it after adding a car.
##   tools/godot/gd.sh tests/car_entries_test.gd

var failures := 0

func _ok(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		failures += 1

func _ready() -> void:
	var cars := CarsDb.selectable()
	_ok(not cars.is_empty(), "there are cars to pick (%d)" % cars.size())
	for c: Dictionary in cars:
		var id: String = c.id
		_ok(CarsDb.BRAND_FREE.has(id), "%s has an invented name and maker" % id)
		_ok(Garage.CARS.has(id), "%s has a garage rarity" % id)
	print("%d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)
