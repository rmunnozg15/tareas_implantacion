# Resultados de la práctica

Pruebas del 13 de diciembre de 2026. Este resumen se reconstruyó a partir de los registros locales de validación. No es una transcripción del vídeo.

1. Los ocho equipos estaban activos. Se registraron 56 pings correctos: siete por máquina, sin contar el propio equipo.
2. Los dos frontales montaron el mismo recurso NFSv4.2, 10.44.0.23:/, de solo lectura. El servidor exportó la carpeta únicamente a 10.44.0.21 y 10.44.0.22, con root_squash. PHP-FPM escuchaba en 10.44.0.23:9000.
3. Los tres nodos Galera estaban en Primary y Synced, con wsrep_cluster_size=3 y wsrep_ready=ON. HAProxy repartió conexiones SQL entre ellos. El intento directo desde el NFS a 10.44.0.41 devolvió ERROR 2002.
4. La prueba de subida por HTTP devolvió 200 y creó el medio 20. Se descargó el mismo PNG por los dos frontales. El registro del balanceador mostró respuestas 200 con backend=10.44.0.21:80 y backend=10.44.0.22:80. En esa prueba, Nginx registró 10.0.2.2 como dirección del visitante, correspondiente al acceso a través de NAT.
5. Con el frontal web 1 apagado, el segundo siguió sirviendo la portada. Al volver a arrancar el primero sin aprovisionamiento se recuperó el reparto.
6. La entrada de prueba 23 apareció como publicada en los tres nodos. Con el tercero apagado, los otros dos conservaron Primary y Synced; WordPress siguió disponible y permitió publicar la entrada 26. Al arrancar de nuevo el tercero, volvió a Synced, el grupo regresó a tres nodos y apareció en él la entrada 26.

Después de grabar se volvieron a comprobar los ocho estados de Vagrant, cuatro respuestas HTTP 200 alternando los dos frontales y el tamaño y estado de Galera en los tres nodos.
