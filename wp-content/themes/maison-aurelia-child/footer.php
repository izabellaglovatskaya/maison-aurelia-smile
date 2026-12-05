<?php
/**
 * Footer of the Maison Aurelia Smile child theme (replaces Hello Elementor's). Fictional data only.
 * The link to the privacy policy leads to the policy page of the current language (Phase 3b-3).
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;
$mas_privacy = mas_privacy_url();
?>
<footer class="mas-footer">
	<span class="mas-gold-line mas-gold-line--diamond" aria-hidden="true"></span>
	<div class="mas-footer__inner">
		<div class="mas-footer__about">
			<p class="mas-footer__name"><span class="mas-monogram" aria-hidden="true"></span><?php echo esc_html( get_bloginfo( 'name' ) ); ?></p>
			<p><?php echo esc_html( mas_t( 'tagline' ) ); ?></p>
		</div>
		<address class="mas-footer__contact">
			<p><span class="mas-footer__label"><?php echo esc_html( mas_t( 'address_label' ) ); ?></span><br>
				<?php echo esc_html( mas_t( 'address_line_1' ) ); ?><br>
				<?php echo esc_html( mas_t( 'address_line_2' ) ); ?></p>
			<p><span class="mas-footer__label"><?php echo esc_html( mas_t( 'phone_label' ) ); ?></span><br>
				<a href="tel:+41220000000">+41 22 000 00 00</a></p>
			<p><span class="mas-footer__label"><?php echo esc_html( mas_t( 'email_label' ) ); ?></span><br>
				<a href="mailto:contact@example.com">contact@example.com</a></p>
		</address>
	</div>
	<?php if ( $mas_privacy ) : ?>
		<p class="mas-footer__links"><a href="<?php echo esc_url( $mas_privacy ); ?>"><?php echo esc_html( mas_t( 'privacy_link' ) ); ?></a></p>
	<?php endif; ?>
	<p class="mas-footer__copy">© <?php echo esc_html( wp_date( 'Y' ) ); ?> <?php echo esc_html( get_bloginfo( 'name' ) ); ?>. <?php echo esc_html( mas_t( 'copyright' ) ); ?></p>
</footer>

<?php wp_footer(); ?>

</body>
</html>
