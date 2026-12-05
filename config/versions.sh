# Pinned versions for scripts/install.sh (WordPress core, one theme, four plugins).
# Plain assignments only: this file is read with `.` by scripts/install.sh and by the tests.
# To update: change a number here, run the tests, and record the change in docs/PLAN.md.
# Chosen on 2026-12-04, the newest stable releases then on wordpress.org.
MAS_WP_VERSION="7.1.5"
MAS_HELLO_VERSION="3.5.2"
MAS_ELEMENTOR_VERSION="4.4.2"
# Contact Form 7: the child theme (inc/booking-form.php) relies on details of its HTML and checks. After an update,
# run the form's browser tests (bash tests/content-isolated.test.sh) before using the new version.
MAS_CF7_VERSION="6.2.6"
MAS_POLYLANG_VERSION="3.9.2"
MAS_RANKMATH_VERSION="1.0.283"
