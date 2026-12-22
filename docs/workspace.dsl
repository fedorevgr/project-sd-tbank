workspace "T-Delivery" "Архитектура международной платформы доставки еды T-Delivery (C4 L0, L1, L2)" {

    !impliedRelationships false

    model {
        properties {
            "structurizr.groupSeparator" "/"
        }

        customer = person "Клиент" "25 млн зарег. · 8 млн · 1.5 -> 5 млн заказов/день · поиск до 10K RPS (x4, x100)"
        restaurant = person "Ресторан-партнёр" "120,000+ точек в 55+ городах · ~50,000 стоп-листов/день"
        courier = person "Курьер" "80,000+ акт. · 50,000 пик · GPS 3..5с (~10..17K/с)"
        ops = person "Операционная команда и поддержка" "55+ городов, 5 стран"

        extPayments = softwareSystem "Платёжные провайдеры и банки" "Visa/MC/МИР, СБП, Apple/Google Pay, M-Pesa, расчётные банки (5 валют)" "External"
        extMaps = softwareSystem "Картографические и геосервисы" "2GIS, Google Maps, OpenStreetMap" "External"
        extComms = softwareSystem "Провайдеры уведомлений" "" "External"
        extOAuth = softwareSystem "Провайдеры аутентификации" "Внешние OAuth IdP (Google, Apple ID и др.)" "External"

        tDelivery = softwareSystem "Платформа T-Delivery" "Международная платформа доставки еды (55+ городов, 5 стран). Команда разработки: 30 человек" {
            !adrs ADR madr
            url "http://localhost:8080/workspace/1/decisions#1"
            properties {
                "ADR" "ADR-0001"
            }

            customerApp = container "Customer App" "Приложение клиента" "iOS / Android" "App"
            restaurantApp = container "Restaurant App" "Приложение ресторана" "Tablet / Web" "App"
            courierApp = container "Courier App" "Приложение курьера" "iOS / Android" "App"
            opsPortal = container "Ops Portal" "Портал операций и поддержки" "Web" "App"

            edgeGroup = container "Точка входа и доступ" "Load Balancer, Rate Limit, API Gateway, Auth (JWT / OTP / OAuth)" {
                properties {
                    "ADR" "ADR-0001"
                }
                apiGateway = component "API Gateway (Edge)" "Load Balancer, Rate Limit, маршрутизация"
                authService = component "Auth Service" "JWT, OAuth, SMS OTP"
            }

            catalogGroup = container "Каталог и рестораны" "Витрина, поиск, меню, стоп-лист, кластер БД каталога (CQRS + CDC)" {
                properties {
                    "ADR" "ADR-0001"
                }
                clientRestaurantSvc = component "ClientRestaurantService" "Каталог, поиск, меню (read-heavy)"
                restaurantSvc = component "RestaurantService" "Меню, стоп-лист, заказы ресторана"

                group "Кластер БД каталога и CQRS-репликация" {
                    restaurantDb = component "Restaurant DB" "PG · S3 · StopList (KV)" "PostgreSQL / S3 / KV" "Database"
                    cdc = component "CDC" "PG -> Mongo / KV" "CDC" "Sync"
                    catalogReadStore = component "Catalog Read Store" "KV · MongoDB (шарды) · S3 Read / CDN" "KV / MongoDB / S3" "Database"
                }
            }

            ordersGroup = container "Заказы и платежи" "Checkout, жизненный цикл заказа, оплаты, возвраты и выплаты" {
                properties {
                    "ADR" "ADR-0001"
                }
                orderSvc = component "OrderService" "Checkout, жизненный цикл заказа"
                orderDb = component "Order DB" "Хранение заказов" "PostgreSQL" "Database"
                paymentSvc = component "PaymentService" "Оплаты, возвраты, выплаты"
                paymentDb = component "Payment DB" "Хранение платежей и выплат" "PostgreSQL" "Database"
                kafka = component "Kafka" "События заказов, доставки, уведомлений и метрик" "Kafka" "Queue"
                notifSvc = component "NotificationService" "Push и SMS рассылка"
                metricsSvc = component "MetricsService" "Метрики, алерты, дашборды"
            }

            deliveryGroup = container "Доставка и гео" "Matching, GPS 50K, трекинг, зоны доставки, маршруты и ETA" {
                properties {
                    "ADR" "ADR-0001"
                }
                deliverySvc = component "DeliveryService" "Matching, GPS 50K, трекинг"
                deliveryDb = component "Delivery DB" "PG · GPS (KV)" "PostgreSQL / KV" "Database"
                geoSvc = component "GeoService" "Зоны доставки, геокодер, ETA"
                geoDb = component "Geo DB & Cache" "PostGIS · KV" "PostGIS / KV" "Database"
            }

            cartGroup = container "Корзина и промо" "Корзина пользователя, промокоды, акции и лояльность" {
                properties {
                    "ADR" "ADR-0001"
                }
                binSvc = component "BinService" "Корзина пользователя"
                binDb = component "Bin DB" "Шардирование по user_id" "PostgreSQL" "Database"
                promoSvc = component "PromoService" "Промокоды, акции"
                promoDb = component "Promo DB" "Промокоды и правила акций" "PostgreSQL" "Database"
            }
        }

        // ============================================================
        // Связи уровня L0 (System Context)
        // ============================================================
        customer -> tDelivery "Ищет меню, оформляет и оплачивает заказы, отслеживает доставку"
        restaurant -> tDelivery "Подтверждает заказы, обновляет меню, стоп-лист и время готовки"
        courier -> tDelivery "Принимает заказы, шлёт GPS, подтверждает доставку"
        ops -> tDelivery "Контролирует метрики городов, разбирает диспуты"

        tDelivery -> extPayments "Проводит оплаты, возвраты, выплаты"
        extPayments -> tDelivery "Подтверждения платежей и колбэки"
        tDelivery -> extMaps "Запрашивает карты, геокодирование, маршруты и дорожную обстановку"
        tDelivery -> extComms "Отправляет push-уведомления, SMS"
        tDelivery -> extOAuth "Выполняет внешнюю OAuth-авторизацию пользователей"

        // ============================================================
        // Связи уровня L1 (Доменные группы и приложения)
        // ============================================================
        customer -> customerApp ""
        restaurant -> restaurantApp ""
        courier -> courierApp ""
        ops -> opsPortal ""

        customerApp -> edgeGroup "HTTPS / WSS"
        restaurantApp -> edgeGroup "HTTPS / WSS"
        courierApp -> edgeGroup "HTTPS / WSS"
        opsPortal -> edgeGroup "HTTPS"

        edgeGroup -> catalogGroup "Каталог, меню, стоп-лист"
        edgeGroup -> deliveryGroup "Смена, GPS, доставка"
        edgeGroup -> ordersGroup "Оформление, статусы, диспуты"
        edgeGroup -> cartGroup "Корзина"

        catalogGroup -> deliveryGroup "Рестораны рядом"
        catalogGroup -> cartGroup "Акции"
        ordersGroup -> cartGroup "Корзина и промокод"
        ordersGroup -> catalogGroup "Стоп-лист и новые заказы"
        ordersGroup -> deliveryGroup "Заказ на доставку" "" "Async"

        deliveryGroup -> extMaps "Карты, геокодер, маршруты"
        ordersGroup -> extPayments "Оплаты, возвраты, выплаты"
        extPayments -> ordersGroup "Подтверждения и колбэки"
        ordersGroup -> extComms "Push и SMS по статусам"
        edgeGroup -> extComms "SMS OTP"
        edgeGroup -> extOAuth "OAuth 2.0"

        // ============================================================
        // Связи уровня L2 (Внутри каждого доменного контура)
        // ============================================================
        // L2: Точка входа и доступ
        customerApp -> apiGateway "HTTPS / WSS"
        restaurantApp -> apiGateway "HTTPS / WSS"
        courierApp -> apiGateway "HTTPS / WSS"
        opsPortal -> apiGateway "HTTPS"
        apiGateway -> authService "Проверка JWT"
        apiGateway -> catalogGroup "Каталог, меню, стоп-лист"
        apiGateway -> ordersGroup "Оформление, статусы, диспуты"
        apiGateway -> deliveryGroup "Смена, GPS, доставка"
        apiGateway -> cartGroup "Корзина"
        authService -> extOAuth "OAuth 2.0"
        authService -> extComms "SMS OTP"

        // L2: Каталог и рестораны (CQRS + CDC)
        edgeGroup -> clientRestaurantSvc "Каталог и меню"
        edgeGroup -> restaurantSvc "Меню, стоп-лист"
        ordersGroup -> restaurantSvc "Стоп-лист и новые заказы"
        clientRestaurantSvc -> catalogReadStore "Read (KV / Mongo / CDN)"
        clientRestaurantSvc -> restaurantDb "Read StopList (KV)"
        clientRestaurantSvc -> deliveryGroup "Рестораны рядом"
        clientRestaurantSvc -> cartGroup "Акции"
        restaurantSvc -> restaurantDb "RW (PG, S3, StopList)"
        restaurantDb -> cdc "Поток изменений PG" "" "Async"
        cdc -> catalogReadStore "Батч-обновление Mongo и кэша" "" "Async"

        // L2: Заказы и платежи (+ Kafka, уведомления, метрики)
        edgeGroup -> orderSvc "Оформление и статусы"
        edgeGroup -> metricsSvc "Дашборды и алерты"
        orderSvc -> orderDb "RW"
        orderSvc -> cartGroup "Корзина и промокод"
        orderSvc -> catalogGroup "Проверка стоп-листа"
        orderSvc -> paymentSvc "Оплата / холд"
        orderSvc -> kafka "События заказа" "" "Async"
        paymentSvc -> paymentDb "RW"
        paymentSvc -> extPayments "Оплаты, возвраты, выплаты"
        extPayments -> paymentSvc "Колбэки оплаты"
        paymentSvc -> kafka "Статус оплаты" "" "Async"
        kafka -> catalogGroup "Новые заказы" "" "Async"
        kafka -> deliveryGroup "Заказ на доставку" "" "Async"
        kafka -> notifSvc "События статусов" "" "Async"
        kafka -> metricsSvc "Поток событий" "" "Async"
        notifSvc -> extComms "Push и SMS"

        // L2: Доставка и гео
        edgeGroup -> deliverySvc "Смена, GPS, доставка"
        ordersGroup -> deliverySvc "Заказ на доставку" "" "Async"
        catalogGroup -> geoSvc "Рестораны рядом"
        deliverySvc -> deliveryDb "RW (GPS / статусы)"
        deliverySvc -> geoSvc "Маршрут и ETA"
        geoSvc -> geoDb "RW"
        geoSvc -> extMaps "Геокодер, карты, маршруты"

        // L2: Корзина и промо
        edgeGroup -> binSvc "Корзина"
        ordersGroup -> binSvc "Состав корзины"
        ordersGroup -> promoSvc "Проверка промокода"
        catalogGroup -> promoSvc "Акции"
        binSvc -> binDb "RW"
        binSvc -> promoSvc "Расчёт скидки"
        promoSvc -> promoDb "Read"
    }

    views {
        systemContext tDelivery "C4_L0" "T-Delivery · C4 L0 (System Context)" {
            include *
        }

        container tDelivery "C4_L1" "T-Delivery · C4 L1 (Доменные группы)" {
            include *
        }

        component edgeGroup "C4_L2_Edge" "T-Delivery · C4 L2 · Точка входа и доступ" {
            include *
        }

        component catalogGroup "C4_L2_Catalog" "T-Delivery · C4 L2 · Каталог и рестораны (CQRS + CDC)" {
            include *
        }

        component ordersGroup "C4_L2_Orders" "T-Delivery · C4 L2 · Заказы и платежи" {
            include *
        }

        component deliveryGroup "C4_L2_Delivery" "T-Delivery · C4 L2 · Доставка и гео" {
            include *
        }

        component cartGroup "C4_L2_Cart" "T-Delivery · C4 L2 · Корзина и промо" {
            include *
        }

        styles {
            element "Element" {
                color #FFFFFF
                background #0B4884
                stroke #083663
                metadata false
            }

            element "Person" {
                shape Person
                background #F8FBFF
                stroke #0B4884
                color #0B4884
                metadata false
            }

            element "External" {
                background #F1F5F9
                stroke #64748B
                color #0F172A
                metadata false
            }

            element "App" {
                background #1D5FA7
                stroke #0B4884
                color #FFFFFF
                metadata false
            }

            element "Database" {
                shape Cylinder
                background #EEF5FC
                stroke #0B4884
                color #0F172A
                metadata false
            }

            element "Queue" {
                shape Pipe
                background #EEF5FC
                stroke #0B4884
                color #0F172A
                metadata false
            }

            element "Sync" {
                background #1D5FA7
                stroke #0B4884
                color #FFFFFF
                metadata false
            }

            element "Group" {
                background #F8FAFC
                stroke #94A3B8
                color #334155
                border dashed
            }

            relationship "Relationship" {
                color #334155
                routing Curved
                thickness 2
            }

            relationship "Async" {
                dashed true
            }
        }
    }
}
