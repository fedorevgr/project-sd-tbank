workspace "T-Delivery" "Архитектура международной платформы доставки еды T-Delivery (C4 L0, L1, L2)" {

    !impliedRelationships false

    model {
        properties {
            "structurizr.groupSeparator" "/"
        }

        // Акторы (1:1 с C4 L0)
        customer = person "Клиент" "25 млн зарег. · 8 млн · 1.5 -> 5 млн заказов/день · поиск до 10K RPS (x4, x100)"
        restaurant = person "Ресторан-партнёр" "120,000+ точек в 55+ городах · ~50,000 стоп-листов/день"
        courier = person "Курьер" "80,000+ акт. · 50,000 пик · GPS 3..5с (~10..17K/с)"
        ops = person "Операционная команда и поддержка" "55+ городов, 5 стран"

        // Внешние системы (1:1 с C4 L0)
        extPayments = softwareSystem "Платёжные провайдеры и банки" "Visa/MC/МИР, СБП, Apple/Google Pay, M-Pesa, расчётные банки (5 валют)" "External"
        extMaps = softwareSystem "Картографические и геосервисы" "2GIS, Google Maps, OpenStreetMap" "External"
        extComms = softwareSystem "Провайдеры уведомлений" "" "External"
        extOAuth = softwareSystem "Провайдеры аутентификации" "Внешние OAuth IdP (Google, Apple ID и др.)" "External"

        // Проектируемая система (L0 -> L1 контейнеры-группы -> L2 компоненты и хранилища)
        tDelivery = softwareSystem "Платформа T-Delivery" "Международная платформа доставки еды (55+ городов, 5 стран). Команда разработки: 30 человек" {
            !adrs ADR madr
            url "http://localhost:8080/workspace/1/decisions#1"
            properties {
                "ADR" "ADR-0001"
            }

            // Клиентские приложения (L1)
            customerApp = container "Customer App" "Приложение клиента" "iOS / Android" "App"
            restaurantApp = container "Restaurant App" "Приложение ресторана" "Tablet / Web" "App"
            courierApp = container "Courier App" "Приложение курьера" "iOS / Android" "App"
            opsPortal = container "Ops Portal" "Портал операций и поддержки" "Web" "App"

            // Общая событийная шина (скрыта на L1 через exclude, видна в связях L2)
            eventBus = container "Event Bus (Kafka)" "Событийная шина заказов, платежей, доставки и уведомлений" "Apache Kafka" "Queue"

            // Группа 0: Точка входа и доступ (компактный L2)
            edgeGroup = container "Точка входа и доступ" "Load Balancer, Rate Limit, API Gateway, Auth (JWT / OTP / OAuth)" {
                properties {
                    "ADR" "ADR-0001"
                }
                loadBalancer = component "Load Balancer · WAF" "Терминация TLS, защита от DDoS, rate limiting при флешмобах x100" "NGINX / Cloud LB"
                apiGateway = component "API Gateway" "Маршрутизация, таймауты, circuit breaker, проверка JWT" "Envoy / Kong"
                authService = component "Auth Service" "Выпуск JWT, вход через OAuth 2.0 и SMS OTP" "Python / FastAPI"
                authCache = component "Auth Cache" "Сессии, refresh-токены и TTL-коды SMS OTP" "Redis" "Database"
            }

            // Группа 1: Каталог и рестораны (глубокий L2: CQRS + CDC + Graceful Degradation)
            catalogGroup = container "Каталог и рестораны" "Витрина, поиск, меню, стоп-лист, кластер БД каталога (CQRS + CDC)" {
                properties {
                    "ADR" "ADR-0001"
                }
                clientRestaurantSvc = component "ClientRestaurantService" "Read-heavy витрина каталога и меню (< 300ms, 10K RPS, флешмоб x100)" "Go"
                recommendationSvc = component "RecommendationService" "Персональные ML-рекомендации; при сбое fallback на кэш популярного (NFR3)" "Python / FastAPI"
                restaurantSvc = component "RestaurantService" "Управление меню, ценами, стоп-листом (< 30с) и подтверждение заказов" "Python / Django"

                group "Кластер БД каталога и CQRS-репликация" {
                    restaurantDb = component "Restaurant DB" "Источник правды по ресторанам, меню и ценам (только запись и write-домен)" "PostgreSQL" "Database"
                    stopListCache = component "StopList Cache" "Оперативное наличие блюд (обновление < 30с, ~50K/день)" "Redis" "Database"
                    mediaStorage = component "Media Storage" "Фото блюд и ресторанов с кэшированием на edge" "S3 / CDN" "Database"
                    cdc = component "CDC" "Поток изменений PG -> батчевое обновление MongoDB и инвалидация кэша" "Debezium" "Sync"
                    catalogCache = component "Catalog Cache" "Многоступенчатый кэш витрины и кэш популярного (fallback)" "Redis" "Database"
                    catalogReadDb = component "Catalog Read DB" "Шарды по 4 регионам и подрегионам + read-реплики, теги и поиск" "MongoDB" "Database"
                }
            }

            // Группа 2: Заказы и платежи (глубокий L2: 99.99% платежи, Outbox, M-Pesa, Surge)
            ordersGroup = container "Заказы и платежи" "Checkout, жизненный цикл заказа, оплаты, возвраты и выплаты" {
                properties {
                    "ADR" "ADR-0001"
                }
                orderSvc = component "OrderService" "Checkout (< 2с), машина состояний, отмены и частичное выполнение (FR2)" "Python / Django"
                pricingSvc = component "PricingService" "Динамическая наценка (surge) в пик x4 по спросу, загрузке и погоде" "Python / FastAPI"
                orderDb = component "Order DB" "Заказы, позиции, статусы и таблица Transactional Outbox" "PostgreSQL" "Database"
                orderOutboxRelay = component "Order Outbox Relay" "Гарантированная публикация событий заказов в Kafka (at-least-once)" "Debezium / Go" "Sync"

                paymentSvc = component "PaymentService" "Идемпотентные оплаты, hold/capture, мульти-эквайринг failover (99.99%), async M-Pesa + сверка колбэков" "Python / FastAPI"
                payoutCashWorker = component "Payout & Cash Worker" "Пакетные выплаты 120K+ ресторанам и 80K+ курьерам, контроль лимита наличных" "Python" "Sync"
                paymentDb = component "Payment DB" "Транзакции, токен-ссылки (без PAN/PCI DSS), реестры выплат и Outbox" "PostgreSQL" "Database"
                paymentOutboxRelay = component "Payment Outbox Relay" "Гарантированная публикация статусов оплаты и возвратов в Kafka" "Debezium / Go" "Sync"
            }

            // Группа 3: Доставка и гео (глубокий L2: 50K GPS, Matching < 10с, PostGIS)
            deliveryGroup = container "Доставка и гео" "Matching, GPS 50K, трекинг, зоны доставки, маршруты и ETA" {
                properties {
                    "ADR" "ADR-0001"
                }
                trackingSvc = component "TrackingService" "Приём 50K GPS каждые 3..5с (~10..17K/с, адаптивно 3G), live-пуш < 1с и fallback на последнюю позицию" "Go"
                trackingStore = component "Tracking Store" "Горячие координаты курьеров и последняя известная позиция (TTL)" "Redis GEO" "Database"
                matchingSvc = component "MatchingService" "Подбор курьера < 10с (JIT во время готовки), batch 2..3, транспорт/кондиционер ОАЭ, лимит наличных" "Go"
                deliverySvc = component "DeliveryService" "Смены курьеров, статусы забора/доставки, подтверждение наличной оплаты" "Python / FastAPI"
                deliveryDb = component "Delivery DB" "Назначения, смены, история доставок и наличный баланс курьеров" "PostgreSQL" "Database"
                geoSvc = component "GeoService" "Полигоны доставки, расчёт ETA, адаптер карт (2GIS/Google/OSM) и ориентиры Африки" "Go"
                geoDb = component "Geo DB" "Координаты ресторанов, часы работы и полигоны зон доставки" "PostgreSQL PostGIS" "Database"
                geoCache = component "Geo Cache" "Кэш геокодирования адресов, ориентиров и матриц маршрутов" "Redis" "Database"
            }

            // Группа 4: Корзина и промо (компактный L2)
            cartGroup = container "Корзина и промо" "Корзина пользователя, промокоды, акции и лояльность" {
                properties {
                    "ADR" "ADR-0001"
                }
                binSvc = component "BinService" "Корзина пользователя, пересчёт при изменении состава" "Python / FastAPI"
                binDb = component "Bin DB" "Эфемерное хранение корзин с TTL (быстрый доступ без тяжёлого шардинга PG)" "Redis Cluster" "Database"
                promoSvc = component "PromoService" "Промокоды, кэшбек, реферальная программа и антифрод-проверки (NFR5)" "Python / FastAPI"
                promoDb = component "Promo DB" "Правила акций, кэшбек-счета и история применений" "PostgreSQL" "Database"
                promoLimitsCache = component "Promo Limits Cache" "Атомарные счётчики лимитов промокодов и защита от накруток" "Redis" "Database"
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
        // Связи уровня L1 (4 доменные группы + приложения)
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
        // Связи уровня L2: Точка входа и доступ (C4_L2_Edge)
        // ============================================================
        customerApp -> loadBalancer "HTTPS / WSS"
        restaurantApp -> loadBalancer "HTTPS / WSS"
        courierApp -> loadBalancer "HTTPS / WSS"
        opsPortal -> loadBalancer "HTTPS"
        loadBalancer -> apiGateway "Очищенный трафик (rate limit)"
        apiGateway -> authService "Проверка JWT / вход"
        authService -> authCache "RW (сессии, OTP)"
        authService -> extOAuth "OAuth 2.0"
        authService -> extComms "SMS OTP"
        apiGateway -> catalogGroup "Каталог, меню, стоп-лист"
        apiGateway -> ordersGroup "Оформление, статусы, диспуты"
        apiGateway -> deliveryGroup "Смена, GPS, трекинг"
        apiGateway -> cartGroup "Корзина и промо"

        // ============================================================
        // Связи уровня L2: Каталог и рестораны (C4_L2_Catalog)
        // ============================================================
        edgeGroup -> clientRestaurantSvc "Каталог, поиск, меню (10K RPS)"
        edgeGroup -> restaurantSvc "Меню, цены, стоп-лист, заказы"
        ordersGroup -> restaurantSvc "Финальная проверка стоп-листа (checkout)"
        eventBus -> restaurantSvc "Новые заказы (Kafka)" "" "Async"

        clientRestaurantSvc -> catalogCache "Read кэш выдачи / популярное"
        clientRestaurantSvc -> catalogReadDb "Read карточки и меню (MongoDB)"
        clientRestaurantSvc -> stopListCache "Read стоп-лист (< 30с)"
        clientRestaurantSvc -> mediaStorage "URL медиа (CDN)"
        clientRestaurantSvc -> recommendationSvc "Персональные рекомендации (fallback на кэш)"
        clientRestaurantSvc -> deliveryGroup "Рестораны в зоне доставки"
        clientRestaurantSvc -> cartGroup "Акции и скидки"
        recommendationSvc -> catalogCache "Read / fallback популярное"
        recommendationSvc -> eventBus "События просмотров и заказов" "" "Async"

        restaurantSvc -> restaurantDb "RW (PG источник правды)"
        restaurantSvc -> stopListCache "Write стоп-лист (< 30с)"
        restaurantSvc -> mediaStorage "Upload фото в S3"
        restaurantSvc -> eventBus "Подтверждение и время готовки" "" "Async"
        restaurantDb -> cdc "WAL / поток изменений PG" "" "Async"
        cdc -> catalogReadDb "Батч-обновление шардов MongoDB" "" "Async"
        cdc -> catalogCache "Инвалидация кэша" "" "Async"

        // ============================================================
        // Связи уровня L2: Заказы и платежи (C4_L2_Orders)
        // ============================================================
        edgeGroup -> orderSvc "Оформление, отмена, статусы, диспуты"
        edgeGroup -> pricingSvc "Расчёт стоимости доставки и surge"
        orderSvc -> pricingSvc "Фиксация цены и surge при checkout"
        orderSvc -> cartGroup "Состав корзины и промокод"
        orderSvc -> catalogGroup "Проверка стоп-листа"
        orderSvc -> paymentSvc "Hold / оплата / возврат"
        orderSvc -> orderDb "RW (заказы + Outbox)"
        orderDb -> orderOutboxRelay "Чтение Outbox" "" "Async"
        orderOutboxRelay -> eventBus "События заказа (OrderCreated, Cancelled)" "" "Async"
        eventBus -> orderSvc "Статусы оплаты, готовки и доставки" "" "Async"

        paymentSvc -> paymentDb "RW (транзакции + Outbox)"
        paymentSvc -> extPayments "Hold, capture, refund, M-Pesa STK Push"
        extPayments -> paymentSvc "Webhooks и колбэки оплаты"
        paymentDb -> paymentOutboxRelay "Чтение Outbox" "" "Async"
        paymentOutboxRelay -> eventBus "События оплаты (OrderPaid, Failed)" "" "Async"

        payoutCashWorker -> paymentDb "Реестры выплат и наличный баланс"
        payoutCashWorker -> extPayments "Пакетные выплаты (batch API)" "" "Async"
        eventBus -> payoutCashWorker "Доставленные и наличные заказы" "" "Async"

        // ============================================================
        // Связи уровня L2: Доставка и гео (C4_L2_Delivery)
        // ============================================================
        edgeGroup -> trackingSvc "Поток GPS (50K курьеров) и live-трекинг"
        edgeGroup -> deliverySvc "Смены, принятие и статусы доставки"
        catalogGroup -> geoSvc "Рестораны поблизости (полигоны)"
        eventBus -> matchingSvc "Заказ готов к подбору (JIT)" "" "Async"

        trackingSvc -> trackingStore "Write горячий GPS / Read последняя позиция"
        trackingSvc -> geoSvc "Пересчёт ETA в реальном времени"
        trackingSvc -> eventBus "Агрегированные события трекинга" "" "Async"

        matchingSvc -> trackingStore "Поиск свободных курьеров рядом (Redis GEO)"
        matchingSvc -> deliveryDb "Проверка смены, транспорта/ОАЭ, лимита наличных"
        matchingSvc -> geoSvc "Матрица расстояний и ETA до ресторана"
        matchingSvc -> deliverySvc "Назначение или переназначение оффера"

        deliverySvc -> deliveryDb "RW (смены, назначения, наличные)"
        deliverySvc -> eventBus "События доставки (PickedUp, Delivered)" "" "Async"

        geoSvc -> geoCache "Read / Write кэш адресов и маршрутов"
        geoSvc -> geoDb "Read полигоны зон (PostGIS)"
        geoSvc -> extMaps "Геокодирование, тайлы, маршруты, пробки"

        // ============================================================
        // Связи уровня L2: Корзина и промо (C4_L2_Cart)
        // ============================================================
        edgeGroup -> binSvc "Добавление и удаление блюд"
        ordersGroup -> binSvc "Получение актуальной корзины"
        ordersGroup -> promoSvc "Валидация и списание промокода"
        catalogGroup -> promoSvc "Список акций для витрины"
        binSvc -> binDb "RW (TTL корзина)"
        binSvc -> catalogGroup "Проверка стоп-листа при добавлении"
        binSvc -> promoSvc "Предварительный расчёт скидки"
        promoSvc -> promoDb "RW (правила, кэшбек, рефералы)"
        promoSvc -> promoLimitsCache "Атомарные лимиты и антифрод-счётчики"
    }

    views {
        systemContext tDelivery "C4_L0" "T-Delivery · C4 L0 (System Context)" {
            include *
        }

        container tDelivery "C4_L1" "T-Delivery · C4 L1 (Доменные группы)" {
            include *
            exclude eventBus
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

            element "Platform" {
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
