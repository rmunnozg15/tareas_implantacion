<?php
/**
 * Plugin Name: Privacidad del laboratorio LEMP
 * Description: Retira los indicadores públicos de versión de WordPress del HTML, los feeds y los recursos del núcleo.
 */
add_action('init', static function () {
    remove_action('wp_head', 'wp_generator');
});
add_filter('the_generator', '__return_empty_string');
function lemp_asset_url($url) {
    $query = wp_parse_url($url, PHP_URL_QUERY);
    if (is_string($query)) {
        parse_str($query, $args);
        if (($args['ver'] ?? null) === get_bloginfo('version')) {
            return remove_query_arg('ver', $url);
        }
    }
    return $url;
}
add_filter('script_loader_src', 'lemp_asset_url', 99);
add_filter('style_loader_src', 'lemp_asset_url', 99);
