/*
    test-acpi.c - Regression tests for ACPI power meters.

    This program is free software; you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation; version 2 of the License.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program; if not, write to the Free Software
    Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
    MA 02110-1301 USA.
*/

#include <stdio.h>
#include <string.h>

#include "../sensors.h"

static int count_chips(const sensors_chip_name *match)
{
	int count = 0, nr = 0;

	while (sensors_get_detected_chips(match, &nr))
		count++;
	return count;
}

static int check_meter(int addr, sensors_subfeature_type type,
		       double expected, const char *unit)
{
	const sensors_chip_name *chip;
	const sensors_feature *feature;
	const sensors_subfeature *sub;
	sensors_chip_name match;
	double value;
	int nr = 0;

	while ((chip = sensors_get_detected_chips(NULL, &nr))) {
		int i = 0;

		if (chip->addr != addr)
			continue;
		feature = sensors_get_features(chip, &i);
		if (!feature || feature->type != (type >> 8))
			continue;
		sub = sensors_get_subfeature(chip, feature, type);
		if (!sub || sensors_get_value(chip, sub->number, &value) ||
		    value != expected || count_chips(chip) != 1 ||
		    strcmp(sensors_get_quantity_unit(
			    sensors_get_subfeature_quantity(sub->type)), unit))
			break;

		/* Only a concrete selector uses the path to break ties. */
		match = *chip;
		match.addr = SENSORS_CHIP_NAME_ADDR_ANY;
		if (count_chips(&match) != 4)
			break;
		match = *chip;
		match.path = NULL;
		if (count_chips(&match) == (addr == 0 ? 2 : 1))
			return 0;
		break;
	}
	fprintf(stderr, "ACPI meter %x, subfeature %x: expected %g %s\n",
		addr, type, expected, unit);
	return 1;
}

int main(void)
{
	int result;

	if (sensors_init(NULL))
		return 1;
	result = check_meter(0, SENSORS_SUBFEATURE_POWER_AVERAGE, 70.535, "W") ||
		 check_meter(1, SENSORS_SUBFEATURE_POWER_AVERAGE, 19.544, "W") ||
		 check_meter(0, SENSORS_SUBFEATURE_ENERGY_INPUT, 22361490.819, "J") ||
		 check_meter(0, SENSORS_SUBFEATURE_ENERGY_AVERAGE_INTERVAL, 0.05, "s") ||
		 check_meter(10, SENSORS_SUBFEATURE_SAMPLES_INPUT, 2, "samples");
	sensors_cleanup();
	return result;
}
