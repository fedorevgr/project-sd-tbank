workspace "T-Delivery" "Архитектура международной платформы доставки еды T-Delivery (C4 L0, L1, L2)" {

    !impliedRelationships false

    model {
        properties {
            "structurizr.groupSeparator" "/"
        }

        // Акторы (1:1 с C4 L0)
        customer = person "Клиент" "25 млн зарег., 8 млн, 1.5 -> 5 млн заказов/день, поиск до 10K RPS (x4, x100)"
        restaurant = person "Ресторан-партнёр" "120,000+ точек в 55+ городах, ~50,000 стоп-листов/день"
        courier = person "Курьер" "80,000+ акт., 50,000 пик, GPS 3..5с (~10..17K/с)"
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
                "ADR" "ADR-0001, ADR-0002"
            }

            // Клиентские приложения (L1)
            customerApp = container "Customer App" "Приложение клиента" "iOS / Android" "App"
            restaurantApp = container "Restaurant App" "Приложение ресторана" "Tablet / Web" "App"
            courierApp = container "Courier App" "Приложение курьера" "iOS / Android" "App"
            opsPortal = container "Ops Portal" "Портал операций и поддержки" "Web" "App"

            // Отдельные очереди Kafka для каждого междоменного взаимодействия (скрыты на L1 через exclude)
            ordersQueue = container "Kafka: Заказы" "Топик orders.events: создание и отмена заказов" "Apache Kafka" "Queue"
            kitchenQueue = container "Kafka: Кухня" "Топик kitchen.events: подтверждение ресторана и время готовки" "Apache Kafka" "Queue"
            deliveryQueue = container "Kafka: Доставка" "Топик delivery.events: назначение, забор, доставка и наличные" "Apache Kafka" "Queue"

            // Группа 0: Точка входа и доступ (компактный L2)
            edgeGroup = container "Точка входа и доступ" "Load Balancer, Rate Limit, API Gateway, Auth (JWT / OTP / OAuth)" {
                properties {
                    "ADR" "ADR-0001, ADR-0002"
                }
                loadBalancer = component "Load Balancer + WAF [NGINX, Cloud LB]" "Терминация TLS, защита от DDoS, rate limiting при флешмобах x100" "NGINX / Cloud LB"
                apiGateway = component "API Gateway [Envoy, Kong]" "Маршрутизация, таймауты, circuit breaker, проверка JWT" "Envoy / Kong"
                authService = component "Auth Service [Python, FastAPI]" "Выпуск JWT, вход через OAuth 2.0 и SMS OTP" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                authCache = component "Auth Cache [Valkey]" "Сессии, refresh-токены и TTL-коды SMS OTP" "Valkey" "Database"
            }

            // Группа 1: Каталог и рестораны (глубокий L2: CQRS + CDC + Graceful Degradation)
            catalogGroup = container "Каталог и рестораны" "Витрина, поиск, меню, стоп-лист, кластер БД каталога (CQRS + CDC)" {
                properties {
                    "ADR" "ADR-0001, ADR-0002"
                }
                clientRestaurantSvc = component "ClientRestaurantService [Go, Gin]" "Read-heavy витрина каталога и меню (< 300ms, 10K RPS, флешмоб x100)" "Go / Gin" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                recommendationSvc = component "RecommendationService [Python, FastAPI]" "Персональные ML-рекомендации; при сбое fallback на кэш популярного (NFR3)" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                restaurantSvc = component "RestaurantService [Python, Django]" "Управление меню, ценами, стоп-листом (< 30с) и подтверждение заказов" "Python / Django" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }

                group "Кластер БД каталога и CQRS-репликация" {
                    restaurantDb = component "Restaurant DB [PostgreSQL]" "Источник правды по ресторанам, меню и ценам (только запись и write-домен)" "PostgreSQL" "Database"
                    stopListCache = component "StopList Cache [Valkey]" "Оперативное наличие блюд (обновление < 30с, ~50K/день)" "Valkey" "Database"
                    mediaStorage = component "Media Storage [S3, CDN]" "Фото блюд и ресторанов с кэшированием на edge" "S3 / CDN" "Database"
                    cdc = component "CDC [Debezium]" "Поток изменений PG -> батчевое обновление MongoDB и инвалидация кэша" "Debezium" "Sync"
                    catalogCache = component "Catalog Cache [Valkey]" "Многоступенчатый кэш витрины и кэш популярного (fallback)" "Valkey" "Database"
                    catalogReadDb = component "Catalog Read DB [MongoDB]" "Шарды по 4 регионам и подрегионам + read-реплики, теги и поиск" "MongoDB" "Database"
                }
            }

            // Группа 2: Заказы и платежи (глубокий L2: 99.99% платежи, Outbox, M-Pesa, Surge)
            ordersGroup = container "Заказы и платежи" "Checkout, жизненный цикл заказа, оплаты, возвраты и выплаты" {
                properties {
                    "ADR" "ADR-0001, ADR-0002"
                }
                orderSvc = component "OrderService [Python, Django]" "Checkout (< 2с), машина состояний, отмены и частичное выполнение (FR2)" "Python / Django" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                pricingSvc = component "PricingService [Python, FastAPI]" "Динамическая наценка (surge) в пик x4 по спросу, загрузке и погоде" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                orderDb = component "Order DB [PostgreSQL]" "Заказы, позиции, статусы и таблица Transactional Outbox" "PostgreSQL" "Database"
                orderOutboxRelay = component "Order Outbox Relay [Debezium, Go]" "Гарантированная публикация событий заказа в топик orders.events (at-least-once)" "Debezium / Go" "Sync"

                paymentSvc = component "PaymentService [Python, FastAPI]" "Идемпотентные оплаты, hold/capture, мульти-эквайринг failover (99.99%), async M-Pesa + сверка колбэков" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                payoutCashWorker = component "Payout & Cash Worker [Python, asyncio]" "Пакетные выплаты 120K+ ресторанам и 80K+ курьерам, контроль лимита наличных" "Python / asyncio" "Sync" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                paymentDb = component "Payment DB [PostgreSQL]" "Транзакции, токен-ссылки (без PAN/PCI DSS), реестры выплат и Outbox" "PostgreSQL" "Database"
                paymentOutboxRelay = component "Payment Outbox Relay [Debezium, Go]" "Гарантированная публикация статусов оплаты и возвратов в топик payments.events" "Debezium / Go" "Sync"
                paymentsQueue = component "Kafka: Платежи" "Топик payments.events: статусы оплат, M-Pesa и возвратов" "Apache Kafka" "Queue"
            }

            // Группа 3: Доставка и гео (глубокий L2: 50K GPS, Matching < 10с, PostGIS)
            deliveryGroup = container "Доставка и гео" "Matching, GPS 50K, трекинг, зоны доставки, маршруты и ETA" {
                properties {
                    "ADR" "ADR-0001, ADR-0002"
                }
                trackingSvc = component "TrackingService [Go, WebSocket]" "Приём 50K GPS каждые 3..5с (~10..17K/с, адаптивно 3G), live-пуш < 1с и fallback на последнюю позицию" "Go / WebSocket" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                trackingStore = component "Tracking Store [Valkey GEO]" "Горячие координаты курьеров и последняя известная позиция (TTL)" "Valkey GEO" "Database"
                matchingSvc = component "MatchingService [Go, gRPC]" "Подбор курьера < 10с (JIT во время готовки), batch 2..3, транспорт/кондиционер ОАЭ, лимит наличных" "Go / gRPC" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                deliverySvc = component "DeliveryService [Python, FastAPI]" "Смены курьеров, статусы забора/доставки, подтверждение наличной оплаты" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                deliveryDb = component "Delivery DB [PostgreSQL]" "Назначения, смены, история доставок и наличный баланс курьеров" "PostgreSQL" "Database"
                geoSvc = component "GeoService [Go, gRPC]" "Полигоны доставки, расчёт ETA, адаптер карт (2GIS/Google/OSM) и ориентиры Африки" "Go / gRPC" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                geoDb = component "Geo DB [PostgreSQL PostGIS]" "Координаты ресторанов, часы работы и полигоны зон доставки" "PostgreSQL PostGIS" "Database"
                geoCache = component "Geo Cache [Valkey]" "Кэш геокодирования адресов, ориентиров и матриц маршрутов" "Valkey" "Database"
            }

            // Группа 4: Корзина и промо (компактный L2)
            cartGroup = container "Корзина и промо" "Корзина пользователя, промокоды, акции и лояльность" {
                properties {
                    "ADR" "ADR-0001, ADR-0002"
                }
                binSvc = component "BinService [Python, FastAPI]" "Корзина пользователя, пересчёт при изменении состава" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                binDb = component "Bin DB [Valkey Cluster]" "Эфемерное хранение корзин с TTL (быстрый доступ без тяжёлого шардинга PG)" "Valkey Cluster" "Database"
                promoSvc = component "PromoService [Python, FastAPI]" "Промокоды, кэшбек, реферальная программа и антифрод-проверки (NFR5)" "Python / FastAPI" {
                    url "http://localhost:8080/workspace/1/decisions#2"
                    properties {
                        "ADR" "ADR-0002"
                    }
                }
                promoDb = component "Promo DB [PostgreSQL]" "Правила акций, кэшбек-счета и история применений" "PostgreSQL" "Database"
                promoLimitsCache = component "Promo Limits Cache [Valkey]" "Атомарные счётчики лимитов промокодов и защита от накруток" "Valkey" "Database"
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

        edgeGroup -> catalogGroup "Каталог, меню, стоп-лист" "HTTP (REST) / WSS"
        edgeGroup -> deliveryGroup "Смена, GPS, доставка" "HTTP (REST) / WSS"
        edgeGroup -> ordersGroup "Оформление, статусы, диспуты" "HTTP (REST) / WSS"
        edgeGroup -> cartGroup "Корзина и промо" "HTTP (REST)"

        catalogGroup -> deliveryGroup "Рестораны рядом" "gRPC"
        catalogGroup -> cartGroup "Акции" "gRPC"
        ordersGroup -> cartGroup "Корзина и промокод" "gRPC"
        ordersGroup -> catalogGroup "Стоп-лист и новые заказы" "gRPC / Kafka"
        ordersGroup -> deliveryGroup "Заказ на доставку" "Kafka" "Async"

        deliveryGroup -> extMaps "Карты, геокодер, маршруты" "HTTPS (REST)"
        ordersGroup -> extPayments "Оплаты, возвраты, выплаты" "HTTPS (REST)"
        extPayments -> ordersGroup "Подтверждения и колбэки" "HTTPS (Webhook)"
        ordersGroup -> extComms "Push и SMS по статусам" "HTTPS (REST)"
        edgeGroup -> extComms "SMS OTP" "HTTPS (REST)"
        edgeGroup -> extOAuth "Внешняя авторизация" "OAuth 2.0 / OIDC"

        // ============================================================
        // Связи уровня L2: Точка входа и доступ (C4_L2_Edge)
        // ============================================================
        customerApp -> loadBalancer "Запросы витрины, заказов и трекинга" "HTTPS / WSS"
        restaurantApp -> loadBalancer "Меню, стоп-лист, приём заказов" "HTTPS / WSS"
        courierApp -> loadBalancer "Смены, офферы, поток GPS" "HTTPS / WSS"
        opsPortal -> loadBalancer "Мониторинг и разбор диспутов" "HTTPS"
        loadBalancer -> apiGateway "Очищенный трафик (rate limit)" "HTTP / WSS"
        apiGateway -> authService "Проверка JWT / вход" "gRPC"
        authService -> authCache "Сессии, refresh-токены, OTP"
        authService -> extOAuth "Внешняя авторизация" "OAuth 2.0 / OIDC (HTTPS)"
        authService -> extComms "Отправка SMS OTP" "HTTPS (REST)"
        apiGateway -> catalogGroup "Каталог, меню, стоп-лист" "HTTP (REST)"
        apiGateway -> ordersGroup "Оформление, статусы, диспуты" "HTTP (REST) / WSS"
        apiGateway -> deliveryGroup "Смена, GPS, live-трекинг" "HTTP (REST) / WSS"
        apiGateway -> cartGroup "Корзина и промо" "HTTP (REST)"

        // ============================================================
        // Связи уровня L2: Каталог и рестораны (C4_L2_Catalog)
        // ============================================================
        edgeGroup -> clientRestaurantSvc "Каталог, поиск, меню (10K RPS)" "HTTP (REST)"
        edgeGroup -> restaurantSvc "Меню, цены, стоп-лист, заказы" "HTTP (REST) / WSS"
        ordersGroup -> restaurantSvc "Финальная проверка стоп-листа (checkout)" "gRPC"
        ordersQueue -> restaurantSvc "Новые и отменённые заказы" "" "Async"

        clientRestaurantSvc -> catalogCache "Read кэш выдачи / популярное"
        clientRestaurantSvc -> catalogReadDb "Read карточки и меню"
        clientRestaurantSvc -> stopListCache "Read стоп-лист (< 30с)"
        clientRestaurantSvc -> mediaStorage "URL медиа"
        clientRestaurantSvc -> recommendationSvc "Персональные рекомендации" "gRPC"
        clientRestaurantSvc -> deliveryGroup "Рестораны в зоне доставки" "gRPC"
        clientRestaurantSvc -> cartGroup "Акции и скидки" "gRPC"
        recommendationSvc -> catalogCache "Read / fallback популярное"
        ordersQueue -> recommendationSvc "История заказов для ML" "" "Async"

        restaurantSvc -> restaurantDb "RW (источник правды)"
        restaurantSvc -> stopListCache "Write стоп-лист (< 30с)"
        restaurantSvc -> mediaStorage "Upload фото блюд"
        restaurantSvc -> kitchenQueue "OrderConfirmed, PrepTimeUpdated" "" "Async"
        restaurantDb -> cdc "WAL / поток изменений" "" "Async"
        cdc -> catalogReadDb "Батч-обновление шардов" "" "Async"
        cdc -> catalogCache "Инвалидация кэша" "" "Async"

        // ============================================================
        // Связи уровня L2: Заказы и платежи (C4_L2_Orders)
        // ============================================================
        edgeGroup -> orderSvc "Оформление, отмена, статусы, диспуты" "HTTP (REST) / WSS"
        edgeGroup -> pricingSvc "Расчёт стоимости доставки и surge" "HTTP (REST)"
        orderSvc -> pricingSvc "Фиксация цены и surge при checkout" "gRPC"
        orderSvc -> cartGroup "Состав корзины и промокод" "gRPC"
        orderSvc -> catalogGroup "Проверка стоп-листа" "gRPC"
        orderSvc -> paymentSvc "Hold / оплата / возврат" "gRPC"
        orderSvc -> orderDb "RW (заказы + Outbox)"
        orderDb -> orderOutboxRelay "Чтение Outbox (WAL)" "" "Async"
        orderOutboxRelay -> ordersQueue "OrderCreated, OrderCancelled" "" "Async"
        kitchenQueue -> orderSvc "Подтверждение и частичное выполнение" "" "Async"
        deliveryQueue -> orderSvc "Статусы доставки заказа" "" "Async"

        paymentSvc -> paymentDb "RW (транзакции + Outbox)"
        paymentSvc -> extPayments "Hold, capture, refund, M-Pesa STK Push" "HTTPS (REST)"
        extPayments -> paymentSvc "Webhooks и колбэки оплаты" "HTTPS (Webhook)"
        paymentDb -> paymentOutboxRelay "Чтение Outbox (WAL)" "" "Async"
        paymentOutboxRelay -> paymentsQueue "OrderPaid, PaymentFailed, Refunded" "" "Async"
        paymentsQueue -> orderSvc "Статусы оплаты и возвратов" "" "Async"

        payoutCashWorker -> paymentDb "Реестры выплат и наличный баланс"
        payoutCashWorker -> extPayments "Пакетные выплаты" "HTTPS (Batch REST)" "Async"
        deliveryQueue -> payoutCashWorker "Доставленные и наличные заказы" "" "Async"

        // ============================================================
        // Связи уровня L2: Доставка и гео (C4_L2_Delivery)
        // ============================================================
        edgeGroup -> trackingSvc "Поток GPS (50K курьеров) и live-трекинг" "WSS / HTTP"
        edgeGroup -> deliverySvc "Смены, принятие и статусы доставки" "HTTP (REST) / WSS"
        catalogGroup -> geoSvc "Рестораны поблизости (полигоны)" "gRPC"
        kitchenQueue -> matchingSvc "Заказ готов к подбору (JIT)" "" "Async"

        trackingSvc -> trackingStore "Write горячий GPS / Read последняя позиция"
        trackingSvc -> geoSvc "Пересчёт ETA в реальном времени" "gRPC"

        matchingSvc -> trackingStore "Поиск свободных курьеров рядом"
        matchingSvc -> deliveryDb "Проверка смены, транспорта/ОАЭ, лимита наличных"
        matchingSvc -> geoSvc "Матрица расстояний и ETA до ресторана" "gRPC"
        matchingSvc -> deliverySvc "Назначение или переназначение оффера" "gRPC"

        deliverySvc -> deliveryDb "RW (смены, назначения, наличные)"
        deliverySvc -> deliveryQueue "CourierAssigned, PickedUp, Delivered, CashCollected" "" "Async"

        geoSvc -> geoCache "Read / Write кэш адресов и маршрутов"
        geoSvc -> geoDb "Read полигоны зон (PostGIS)"
        geoSvc -> extMaps "Геокодирование, тайлы, маршруты, пробки" "HTTPS (REST)"

        // ============================================================
        // Связи уровня L2: Корзина и промо (C4_L2_Cart)
        // ============================================================
        edgeGroup -> binSvc "Добавление и удаление блюд" "HTTP (REST)"
        ordersGroup -> binSvc "Получение актуальной корзины" "gRPC"
        ordersGroup -> promoSvc "Валидация и списание промокода" "gRPC"
        catalogGroup -> promoSvc "Список акций для витрины" "gRPC"
        binSvc -> binDb "RW (TTL корзина)"
        binSvc -> catalogGroup "Проверка стоп-листа при добавлении" "gRPC"
        binSvc -> promoSvc "Предварительный расчёт скидки" "gRPC"
        promoSvc -> promoDb "RW (правила, кэшбек, рефералы)"
        promoSvc -> promoLimitsCache "Атомарные лимиты и антифрод-счётчики"
    }

    views {
        systemContext tDelivery "C4_L0" "T-Delivery: C4 L0 (System Context)" {
            include *
        }

        container tDelivery "C4_L1" "T-Delivery: C4 L1 (Доменные группы)" {
            include *
            exclude ordersQueue kitchenQueue deliveryQueue
        }

        component edgeGroup "C4_L2_Edge" "T-Delivery: C4 L2 - Точка входа и доступ" {
            include *
        }

        component catalogGroup "C4_L2_Catalog" "T-Delivery: C4 L2 - Каталог и рестораны (CQRS + CDC)" {
            include *
        }

        component ordersGroup "C4_L2_Orders" "T-Delivery: C4 L2 - Заказы и платежи" {
            include *
        }

        component deliveryGroup "C4_L2_Delivery" "T-Delivery: C4 L2 - Доставка и гео" {
            include *
        }

        component cartGroup "C4_L2_Cart" "T-Delivery: C4 L2 - Корзина и промо" {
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
