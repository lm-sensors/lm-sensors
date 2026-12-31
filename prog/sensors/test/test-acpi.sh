#!/bin/sh
# Exercise the production CLI and API without reading the host configuration.
set -eu
# GNU make also invokes recursive recipes during a dry run.
: "${MAKEFLAGS:=}"
case ${MAKEFLAGS%% *} in *[nqt]*) exit 0 ;; esac

export LC_ALL=C
data=$PWD/prog/sensors/test/data
thinkpad=$PWD/configs/Lenovo/ThinkPad-X120e.conf
root=$(mktemp -d "$PWD/lib/test/acpi.XXXXXX")
trap 'rm -rf "$root"' EXIT

# ACPI_TEST_PREBUILT=1 reuses the instrumented binaries in CI. Build them
# with ETCDIR=etc METER_FILE=etc/power-meters so paths resolve under $root.
# For normal builds, compile a private copy with the same paths.
build=$PWD
if [ "${ACPI_TEST_PREBUILT:-0}" != 1 ]; then
	build=$root
	mkdir -p "$root/lib/test" "$root/prog/sensors"
	cp Makefile version.h "$root"
	cp lib/Module.mk lib/*.[chly] lib/libsensors.map "$root/lib"
	cp lib/test/Module.mk lib/test/*.c "$root/lib/test"
	cp prog/sensors/Module.mk prog/sensors/*.[ch] "$root/prog/sensors"
	"${1:-make}" -s -C "$root" SRCDIRS="lib prog/sensors lib/test" \
		PREFIX="$root" ETCDIR=etc METER_FILE=etc/power-meters \
		all-lib prog/sensors/sensors lib/test/test-acpi
fi
mkdir "$root/etc"
cp etc/power-meters "$root/etc"
cd "$root"
export LD_LIBRARY_PATH="$build/lib"
sensors=$build/prog/sensors/sensors
# Git does not preserve the read-only mode of the average attributes.
cp -R "$data/vera" "$data/grace" .
chmod 444 ./*/class/hwmon/hwmon*/power1_average
export SENSORS_SYSFS_ROOT="$root/vera"

# A later chip block wins. Within one block prefer the logical label.
cat > etc/sensors3.conf <<'EOF'
chip "power_meter-acpi-*"
    label energy1 "Base"
chip "power_meter-acpi-0"
    label power1 "CPU energy"
chip "power_meter-acpi-a"
    label power1 "Physical"
    label samples1 "Throttle"
EOF
"$sensors" -J > out
jq -S . out | diff -u "$data/vera.json" -
"$sensors" > out
grep -Eq '^Throttle: +2 samples$' out
grep -Eq '^CPU energy: +22\.36 MJ \(interval = +0\.05 s\)$' out
"$sensors" -u > out
grep -Eq '^ +samples1_input: +2\.000$' out

# An explicit file bypasses counter detection but uses the ACPI names.
cat > meters.conf <<'EOF'
chip "power_meter-isa-*"
    ignore power1
chip "power_meter-acpi-*"
    set power1_average_interval 0.125
EOF
"$sensors" -c meters.conf -j > out
jq -S . out | diff -u "$data/vera-j.json" -

meter=vera/class/hwmon/hwmon2
chmod u+w "$meter/power1_average_interval"
"$sensors" -c meters.conf -s power_meter-acpi-0
grep -qx 125 "$meter/power1_average_interval"
echo 50 > "$meter/power1_average_interval"

# Both names must address the original interval file and hide the same input.
for name in power1 energy1; do
	cat > etc/sensors3.conf <<EOF
chip "power_meter-acpi-0"
    set ${name}_average_interval 0.125
    ignore $name
EOF
	"$sensors" -s power_meter-acpi-0
	grep -qx 125 "$meter/power1_average_interval"
	echo 50 > "$meter/power1_average_interval"
	"$sensors" -J > out
	jq -e '."power_meter-acpi-0" == {"Adapter":"ACPI interface"}' out > /dev/null
done

rm etc/sensors3.conf

# A power limit or writable average disqualifies an otherwise known counter.
echo 1000000 > "$meter/power1_average_max"
sample=vera/class/hwmon/hwmon3/power1_average
chmod u+w "$sample"
"$sensors" -j > out
jq -S . out | diff -u "$data/vera-j.json" -
rm "$meter/power1_average_max"
chmod 444 "$sample"

export SENSORS_SYSFS_ROOT="$root/grace"
"$sensors" -J > out
jq -S . out | diff -u "$data/grace.json" -

# Combine both address-zero meters for the API selector checks.
cp -R vera/. grace
"$build/lib/test/test-acpi"

# A nonzero ACPI instance must not rename an unrelated hwmon device.
battery=grace/devices/acpi/PNP0C0A:01
mkdir -p "$battery/hwmon4"
ln -s ../../../bus/acpi "$battery/subsystem"
ln -s .. "$battery/hwmon4/device"
ln -s ../../devices/acpi/PNP0C0A:01/hwmon4 grace/class/hwmon/hwmon4
echo BAT1 > "$battery/hwmon4/name"
echo 12000 > "$battery/hwmon4/in0_input"
"$sensors" -c "$thinkpad" -J 'BAT1-acpi-*' > out
jq -e '."BAT1-acpi-0".in0.label == "Battery voltage"' out > /dev/null
