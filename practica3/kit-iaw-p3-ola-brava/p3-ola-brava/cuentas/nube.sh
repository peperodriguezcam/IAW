#!/usr/bin/env bash
# nube.sh — La nube de Ola Brava con un solo login. Junta, en orden, las órdenes que he lanzado a mano en A5 y A6.
# Se lanza desde esta carpeta, con el escenario arrancado:  bash nube.sh
# Las contraseñas salen de .env: aquí no hay ninguna.
source .env
occ() { docker compose exec -T -u www-data nube php occ "$@"; }
kc()  { docker compose exec -T -e HOME=/tmp sso /opt/keycloak/bin/kcadm.sh "$@"; }

echo "— A5 · La base de datos y Nextcloud —"
docker compose exec -T db mariadb -uroot -p"$BD_ROOT_CLAVE" -e "
  CREATE DATABASE IF NOT EXISTS nube CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
  CREATE USER IF NOT EXISTS 'nube'@'%' IDENTIFIED BY '$NUBE_BD_CLAVE';
  GRANT ALL ON nube.* TO 'nube'@'%';"
# ✍️ A5: instalar Nextcloud con occ, su dirección y las apps de la escuela
source .env
docker compose exec -T -u www-data nube php occ maintenance:install \
  --database=mysql --database-host=db --database-name=nube \
  --database-user=nube --database-pass="$NUBE_BD_CLAVE" \
  --admin-user=admin --admin-pass="$NUBE_ADMIN_CLAVE"

docker compose exec -u www-data nube php occ config:system:set trusted_domains 1 --value=nube.localhost:8471

docker compose exec -u www-data nube php occ config:system:set overwrite.cli.url --value=https://nube.localhost:8471

for a in calendar contacts deck; do
  docker compose exec -u www-data nube php occ app:install "$a"
done
# ✍️ A6: Keycloak (el realm, los grupos, las personas, el cliente) y que Nextcloud se fíe de él
echo "— A6 · Keycloak: el realm, los grupos y las personas —"
kc config credentials --server http://localhost:8080 --realm master --user admin --password "$SSO_ADMIN_CLAVE"
kc create realms -s realm=olabrava -s enabled=true -s displayName="Ola Brava"
kc update realms/olabrava -s internationalizationEnabled=true -s 'supportedLocales=["es","en"]' -s defaultLocale=es
kc create groups -r olabrava -s name=direccion
kc create groups -r olabrava -s name=monitores
kc create users -r olabrava -s username=nerea -s email=nerea@olabrava.localhost -s firstName=Nerea -s lastName=Campos \
    -s emailVerified=true -s enabled=true
kc set-password -r olabrava --username nerea --new-password "$CLAVE_PERSONAL"
u=$(kc get users -r olabrava -q username=nerea --fields id --format csv --noquotes)
g=$(kc get groups -r olabrava -q search=direccion --fields id --format csv --noquotes)
kc update users/$u/groups/$g -r olabrava -s realm=olabrava -s userId=$u -s groupId=$g -n
kc create users -r olabrava -s username=tomas -s email=tomas@olabrava.localhost -s firstName=Tomas -s lastName=Vera \
    -s emailVerified=true -s enabled=true
kc set-password -r olabrava --username tomas --new-password "$CLAVE_PERSONAL"
u=$(kc get users -r olabrava -q username=tomas --fields id --format csv --noquotes)
g=$(kc get groups -r olabrava -q search=monitores --fields id --format csv --noquotes)
kc update users/$u/groups/$g -r olabrava -s realm=olabrava -s userId=$u -s groupId=$g -n
kc create users -r olabrava -s username=irene -s email=irene@olabrava.localhost -s firstName=Irene -s lastName=Lago \
    -s emailVerified=true -s enabled=true
kc set-password -r olabrava --username irene --new-password "$CLAVE_PERSONAL"
u=$(kc get users -r olabrava -q username=irene --fields id --format csv --noquotes)
g=$(kc get groups -r olabrava -q search=monitores --fields id --format csv --noquotes)
kc update users/$u/groups/$g -r olabrava -s realm=olabrava -s userId=$u -s groupId=$g -n

$K create clients -r empresa -s clientId=nextcloud -s protocol=openid-connect -s publicClient=false \
   -s secret="$CLIENTE_SECRETO" -s standardFlowEnabled=true -s directAccessGrantsEnabled=false \
   -s 'redirectUris=["https://nube.localhost:8471/apps/user_oidc/code"]' -s 'webOrigins=["https://nube.localhost:8471"]'

c=$($K get clients -r olabrava -q clientId=nextcloud --fields id --format csv --noquotes)
$K create clients/$c/protocol-mappers/models -r olabrava -s name=grupos -s protocol=openid-connect \
   -s protocolMapper=oidc-group-membership-mapper \
   -s 'config={"claim.name":"groups","full.path":"false","id.token.claim":"true","access.token.claim":"true","userinfo.token.claim":"true"}'

occ config:app:set user_oidc allow_insecure_http --value=1 --type=boolean

occ app:install user_oidc
occ user_oidc:provider keycloak --clientid=nextcloud --clientsecret="$CLIENTE_SECRETO" \
   --discoveryuri=https://sso:8080/realms/olabrava/.well-known/openid-configuration \
   --unique-uid=0 --mapping-uid=preferred_username --mapping-display-name=name --mapping-email=email \
   --group-provisioning=1 --mapping-groups=groups
