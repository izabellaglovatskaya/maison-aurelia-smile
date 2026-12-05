<?php
/**
 * Header of the Maison Aurelia Smile child theme (replaces Hello Elementor's): head, skip link, demo notice,
 * site name, primary menu (Polylang menu location "primary") and the FR / EN language switcher. Each switcher link
 * is read as its visible code followed by the language name, e.g. "FR (Français)" (WCAG 2.5.3, label in name).
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;
$mas_home = function_exists( 'pll_home_url' ) ? pll_home_url() : home_url( '/' );
?>
<!doctype html>
<html <?php language_attributes(); ?>>
<head>
	<meta charset="<?php bloginfo( 'charset' ); ?>">
	<meta name="viewport" content="width=device-width, initial-scale=1">
	<?php wp_head(); ?>
</head>
<body <?php body_class(); ?>>
<?php wp_body_open(); ?>

<a class="mas-skip-link" href="#content"><?php echo esc_html( mas_t( 'skip' ) ); ?></a>

<header class="mas-header">
	<div class="mas-demo-notice">
		<p><strong class="mas-demo-notice__label"><?php echo esc_html( mas_t( 'demo_label' ) ); ?></strong>
			<span><?php echo esc_html( mas_t( 'demo_text' ) ); ?></span></p>
	</div>
	<div class="mas-header__inner">
		<p class="mas-site-title"><a href="<?php echo esc_url( $mas_home ); ?>" rel="home"><span class="mas-monogram" aria-hidden="true"></span><?php echo esc_html( get_bloginfo( 'name' ) ); ?></a></p>
		<nav class="mas-nav" aria-label="<?php echo esc_attr( mas_t( 'nav_main' ) ); ?>">
			<?php
			wp_nav_menu(
				array(
					'theme_location' => 'primary',
					'container'      => false,
					'menu_class'     => 'mas-nav__list',
					'fallback_cb'    => false,
					'depth'          => 1,
				)
			);
			?>
		</nav>
		<nav class="mas-lang" aria-label="<?php echo esc_attr( mas_t( 'nav_lang' ) ); ?>">
			<ul class="mas-lang__list">
				<?php foreach ( mas_language_links() as $mas_slug => $mas_l ) : ?>
					<li><a href="<?php echo esc_url( $mas_l['url'] ); ?>" lang="<?php echo esc_attr( $mas_slug ); ?>" hreflang="<?php echo esc_attr( $mas_slug ); ?>"<?php echo $mas_l['current'] ? ' aria-current="true"' : ''; ?>><?php echo esc_html( strtoupper( $mas_slug ) ); ?><span class="mas-sr-only"> (<?php echo esc_html( mas_t( 'lang_' . $mas_slug, $mas_slug ) ); ?>)</span></a></li>
				<?php endforeach; ?>
			</ul>
		</nav>
	</div>
	<span class="mas-gold-line" aria-hidden="true"></span>
</header>
