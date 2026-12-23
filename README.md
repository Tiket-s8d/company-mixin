# Company Mixin

Локальная сборка на Jsonnet. Kubernetes Mixin 1.6.0 и его зависимости закреплены в jsonnetfile.lock.json. Настройки читаются прямо из config.libsonnet. Кластер, kubeconfig и доступ к VictoriaMetrics для сборки и тестов не требуются.

## Запуск на macOS

Из каталога с Makefile выполните

```sh
brew install jsonnet jsonnet-bundler
make install
make generate
make test
```

Нужны make и установленный vmalert-tool в PATH. Для бинарника с другим именем задайте абсолютный путь, например `make test VMALERT_TOOL="$HOME/bin/vmalert-tool-darwin-arm64-prod"`. На Intel выбирайте amd64. Проверено с go-jsonnet 0.21.0, jb 0.6.0 и vmalert-tool 1.158.0 на Windows. Инструменты и зависимости в архив не включены.

## Сборка одного примера

После `make install` выполните из корня проекта

```sh
make example FILE=oomkilled.jsonnet
```

Можно передать и `FILE=oomkilled` или `FILE=examples/oomkilled.jsonnet`.
В `generated/examples/oomkilled/` появятся `rules.yaml` для vmalert и `vmrule.yaml` для VictoriaMetrics Operator. Оба файла содержат один и тот же алерт. Выберите один формат. Команда работает локально и сохраняет основную сборку.

| FILE | Алерт |
|---|---|
| `crashloop.jsonnet` | KubePodCrashLooping |
| `pod-not-ready.jsonnet` | KubePodNotReady |
| `pod-pending.jsonnet` | KubePodPending |
| `pod-unschedulable.jsonnet` | KubePodUnschedulable |
| `pod-unknown.jsonnet` | KubePodUnknown |
| `pod-failed.jsonnet` | KubePodFailed |
| `pod-evicted.jsonnet` | KubePodEvicted |
| `pod-stuck-terminating.jsonnet` | KubePodStuckTerminating |
| `container-waiting.jsonnet` | KubeContainerWaiting |
| `replicas-mismatch.jsonnet` | KubeDeploymentReplicasMismatch |
| `rollout-stuck.jsonnet` | KubeDeploymentRolloutStuck |
| `oomkilled.jsonnet` | KubeContainerOOMKilled |
| `frequent-restarts.jsonnet` | KubeContainerFrequentRestarts |
| `image-pull-failed.jsonnet` | KubeContainerImagePullFailed |
| `service-down.jsonnet` | ServiceDown |
| `service-not-ready.jsonnet` | ServiceNotReady |
| `service-partially-ready.jsonnet` | ServicePartiallyReady |
| `service-metrics-missing.jsonnet` | ServiceMetricsMissing |
| `service-major-dependency-down.jsonnet` | ServiceMajorDependencyDown |
| `service-minor-dependency-down.jsonnet` | ServiceMinorDependencyDown |
| `service-dependency-degraded.jsonnet` | ServiceDependencyDegraded |

Для исключённого из основного профиля алерта пример берёт параметры из `defaults.libsonnet`. Команда `make example FILE=pod` собирает весь набор Pod и контейнеров (12 правил по умолчанию), recording rules и дашборд Pod в `generated/examples/pod/`. В набор входят и правила Pod из `defaults.libsonnet`, исключённые из основного профиля. Для выборочной установки используйте `make generate` со своим списком `alerts`.

## Дашборды Middleware

Собрать все пять дашбордов или один из них можно из корня проекта

```sh
make example FILE=middleware
make example FILE=kafka
make example FILE=rabbitmq
make example FILE=redis
make example FILE=mongodb
make example FILE=cassandra
```

Первая команда сохраняет пять JSON в `generated/examples/middleware/`. Например, команда для Kafka сохраняет только `generated/examples/kafka/kafka.json`. Общая сборка `make generate` включает те же файлы в `generated/dashboards/`. Дашборды описаны на Jsonnet в `lib/middleware/` и работают без дополнительных recording rules.

Импортируйте нужный JSON в Grafana через **Dashboards → New → Import**. Выберите Prometheus-источник, подключённый к VictoriaMetrics, затем **Job** и **Instance**. Одна пара `job` и `instance` должна соответствовать одной цели сбора. Это особенно важно для Kafka, где несколько экспортеров могут возвращать одни и те же смещения. Счётчики показывают скорость за последние 5 минут, таблицы — значения на конец выбранного периода. Все блоки можно свернуть.

| Файл | Источник и метрика для выбора цели | Основные показатели |
|---|---|---|
| `kafka.json` | [kafka_exporter](https://github.com/danielqsj/kafka_exporter) · `kafka_brokers` | Брокеры, партиции без лидера, проблемы репликации, рост смещений, lag по топикам, группам и партициям |
| `rabbitmq.json` | [rabbitmq_prometheus](https://www.rabbitmq.com/docs/prometheus) · `rabbitmq_process_resident_memory_bytes` | Подключения, публикации, подтверждения, повторная доставка, очереди, пороги памяти и диска |
| `redis.json` | [redis_exporter](https://github.com/oliver006/redis_exporter) · `redis_up` | Клиенты, команды в секунду, доля попаданий в кеш, память, вытеснения, ключи и среднее время команд |
| `mongodb.json` | [Percona MongoDB Exporter](https://github.com/percona/mongodb_exporter) · `mongodb_up` | Подключения, операции, задержки, WiredTiger, сеть, отставание реплик и клиентские запросы |
| `cassandra.json` | [JMX Exporter с правилами Cassandra](https://github.com/prometheus/jmx_exporter/blob/main/examples/cassandra.yml) · `cassandra_compaction_pendingtasks` | Чтение и запись по keyspace, p95 и p99, данные на диске, compaction, отброшенные сообщения и таймауты |

Если список **Job** пуст, выполните в Explore запрос вида `count by (job, instance) (kafka_brokers)`, подставив метрику из таблицы. Проверьте имена метрик и меток в своём экспортере. Сборка не устанавливает экспортеры и не меняет настройки сбора.

- **Kafka.** Отрицательный lag исключается как неизвестный. Рост смещения — оценка активности записи. Уплотнение данных может оставлять пропуски между смещениями.
- **RabbitMQ.** Для агрегированных данных оставьте Virtual host и Queue в положении All. Для отдельных очередей нужны метки `vhost` и `queue`, например из [эндпоинта /metrics/per-object](https://www.rabbitmq.com/docs/prometheus#prometheus-endpoint-per-object). Фильтры очередей не ограничивают счётчики каналов и ресурсы ноды.
- **Redis.** При отсутствии обращений к кешу доля попаданий остаётся пустой. Значение `maxmemory=0` скрывает линию лимита. Для разбивки по командам требуются счётчики с меткой `cmd`.
- **MongoDB.** Серверные панели используют `mongodb_ss_*` и `mongodb_rs_members_optimeDate`. Для отставания нужны данные о primary и secondary одного replica set. Два блока **Application** используют `dd_service_mongo_request_duration_seconds_{count,sum,bucket}` с метками `service`, `db_statement` и `error`. Выберите приложение в **Client service**. Эти метрики описывают его обращения ко всем MongoDB, так как в них нет привязки к выбранному серверу.
- **Cassandra.** JMX scrape показывает доступность цели сбора. Процентили берутся для выбранной ноды по каждому keyspace. Учитываются счётчики с суффиксом `_total` и без него. При другом профиле JMX имена могут отличаться.

## Алерты Service Health и Dependencies

Все семь правил включены в `make generate`. Каждое правило проверяет все сервисы с непустой меткой `service_name` в источнике vmalert. Например, для проверки одного правила выполните `make example FILE=service-major-dependency-down`. Файлы появятся в `generated/examples/service-major-dependency-down/`.

| Алерт | Условие для экземпляров, приславших данные | Severity | for |
|---|---|---|---|
| ServiceDown | Ни один экземпляр не сообщает об успешном Up | critical | 2m |
| ServiceNotReady | Ни один экземпляр не готов | critical | 3m |
| ServicePartiallyReady | Часть экземпляров готова, остальные нет | warning | 5m |
| ServiceMetricsMissing | У активного workload пропала ранее наблюдаемая метрика Up или Ready | warning | 5m |
| ServiceMajorDependencyDown | Проверка зависимости `major` не проходит ни у одного экземпляра | critical | 3m |
| ServiceMinorDependencyDown | Проверка зависимости `minor` не проходит ни у одного экземпляра | warning | 10m |
| ServiceDependencyDegraded | Проверка одной зависимости проходит только у части экземпляров | warning | 5m |

У дашборда и алертов общий расчёт в `lib/service-health.libsonnet`. Значения `serviceLabel` и `healthyValue` применяются к обоим. Учитываются только 0 и 1. При полном отказе в описании видно число ответивших экземпляров, например `0/5`, при частичном — процент успешных проверок. Отсутствие данных само по себе не вызывает ServiceDown. Up и Ready проверяются независимо, поэтому ServiceDown и ServiceNotReady могут сработать одновременно.

Правила зависимостей сохраняют точные метки вызывающего сервиса, `component_type`, `component_name` и `component_severity`. Они показывают результат проверки со стороны вызывающего сервиса. Поиск похожих имён в Grafana не влияет на алерты.

**ServiceMetricsMissing** проверяет `service_up_status` и `service_ready_status` по отдельности. Метка `missing_metric` указывает пропавшую метрику. Для каждой из них требуется хотя бы один образец за `serviceMetricsLookback` (по умолчанию 24 часа) и Deployment или StatefulSet с именем `<workload>.<namespace>` в метке сервиса и желаемым числом реплик больше нуля. Используются `kube_deployment_spec_replicas` и `kube_statefulset_replicas`. Таймер `for` начинается, когда VictoriaMetrics перестаёт возвращать все ряды этой метрики для сервиса. Если окно истории истекло или пропали данные о желаемых репликах, правило перестаёт видеть сервис. Сервисы без namespace и ещё ни разу не поступавшие метрики в эту проверку не входят.

Укажите адрес своей Grafana в `config.libsonnet`, чтобы получить полную ссылку в аннотации `dashboard_url`. По умолчанию путь относительный. Пример настройки адреса и задержки одного правила

```jsonnet
(import 'defaults.libsonnet') {
  grafanaUrl: 'https://grafana.example.com',
  alerts+: { ServiceDown+: { 'for': '3m' } },
}
```

## Состояние сервиса и зависимостей

Собрать только дашборд можно командой `make example FILE=dependencies`. В Grafana импортируйте `generated/examples/dependencies/service-dependencies.json` и выберите источник Prometheus, подключённый к VictoriaMetrics. Дашборд использует MetricsQL и встроенную панель State timeline. Дополнительные recording rules не нужны. В общей сборке файл находится в `generated/dashboards/`.

Выберите один сервис в Service. В блоке **Service & dependency health** на одной временной шкале идут Service Up, Service Ready и отдельная строка для каждой зависимости. Фильтры Type, Component и Severity ограничивают только зависимости. Даже если ни одна из них не подходит, Up и Ready остаются видны при наличии данных.

Service выбирает одно полное значение метки по точному совпадению. Например, для `service_X.namespace_service` в запрос попадает `service_name="service_X.namespace_service"`. Точка и суффикс namespace сохраняются. По умолчанию используется метка `service_name`. Если все три метрики используют `service`, задайте `serviceLabel: 'service'` в `config.libsonnet` и пересоберите дашборд. Одинаковые полные имена в разных окружениях будут объединены, поэтому используйте источник с подходящей областью данных.

```promql
service_component_health_status{service_name="X",component_type="database",component_name="postgresql",component_severity="major"} 1
service_component_health_status{service_name="X",component_type="service",component_name="Y",component_severity="minor"} 0
service_ready_status{service_name="X"} 1
service_up_status{service_name="X"} 1
```

Для этих рядов X показывает Up и Ready. На графе две прямые связи — зелёная к database:postgresql и красная к Y. Важность major или minor показывается отдельно от доступности. Состояние Y отражает проверку со стороны X. Собственный Up сервиса Y может отличаться.

Для входных Gauge по умолчанию 1 означает успех, 0 — отказ. Для обратной шкалы задайте `healthyValue: 0` в `config.libsonnet`. В каждой точке времени Up и Ready рассчитываются независимо. Зависимости группируются по сервису, типу, имени компонента и важности.

| Успешные проверки среди полученных | Код панели | Цвет | Состояние |
|---|---|---|---|
| Все, например 4/4 | 2 | Зелёный | Healthy |
| Часть, например 1/4 или 3/4 | 1 | Оранжевый | Partial |
| Ни одной, например 0/4 | 0 | Красный | Unavailable |
| Нет двоичных значений | — | Пробел | Нет данных |

Для двоичных результатов сумма минимума и максимума даёт эти три кода. Например, если одна реплика X сообщает об отказе Y, а вторая видит Y доступным, связь с Y становится оранжевой. В таблице **Healthy / reporting** будет 1/2. Счётчики **Partial** и **Unavailable** учитывают разные группы зависимостей.

Расчёт опирается на поступившие ряды. Доля соответствует числу реплик, если каждая публикует один отдельный ряд на проверку. Пропавшие ряды не считаются отказом, а по единственной двоичной серии частичную деградацию определить нельзя.

### Переход к зависимому сервису

Нажмите на узел в **Dependency map** или на интервал в **Health history** и выберите **Find matching services**. Откроется таблица **Components** с фильтром по этой зависимости. Можно сразу перейти к таблице в блоке **Current status**. В колонке **Service dashboard** нажмите на нужное полное имя. Новая вкладка сохранит источник данных и границы времени. При импорте сохраните UID дашборда `company-service-dependencies`.

| Component | Health | Healthy / reporting | Service dashboard |
|---|---|---|---|
| MessaginService | Partial | 1/2 | messaging-service.billing |
| MessaginService | Partial | 1/2 | messaging-service.shop |

Каждая строка предлагает отдельный переход. Статус и доля успешных проверок относятся к одной проверке со стороны вызывающего сервиса. В счётчиках и истории эта зависимость учитывается один раз. Если совпадений нет, строка остаётся без ссылки.

MetricsQL ищет кандидатов только для `component_type="service"` среди сервисов, у которых на момент запроса есть хотя бы одна из трёх метрик здоровья. Значение 0 тоже учитывается. Поиск игнорирует регистр, дефисы, пробелы и подчёркивания. Суффикс `Service` отбрасывается, если перед ним есть хотя бы три символа. Например, `MessaginService` даёт префикс `messagin`. Для префиксов длиной от 3 до 63 символов выводятся все имена с таким началом, для остальных требуется совпадение целиком. Короткое имя без namespace ищется во всех namespace, а `MessagingService.billing` ограничивает поиск областью `billing`. Совпадение имени само по себе не подтверждает связь.

Если точное имя уже известно, **Open service** на графе и временной шкале позволяет перейти напрямую без поиска. Для `X.shop` имя `Y` ведёт на `Y.shop`, а `Y.backend` — на `Y.backend`. У X без namespace имя остаётся Y.

### HTTP

Под общей шкалой находится сворачиваемый блок входящих HTTP-запросов выбранного сервиса. Все графики используют скользящее окно 5 минут и объединяют маршруты и реплики. Фильтры зависимостей на них не влияют.

| Панель | Что показывает |
|---|---|
| Incoming requests · RPS | Среднее число запросов в секунду по всем кодам, включая запросы без кода ответа. |
| Response time · p95 / p99 | 95-й и 99-й перцентили времени ответа. Скорости изменения бакетов суммируются по `le` до расчёта перцентилей. |
| HTTP errors · RPS | Отдельные линии ответов 4xx (включая 404) и 5xx в секунду. |
| HTTP errors · share | Доля каждого класса среди ответов с кодами 100–599. При отсутствии ответов процент не определён. |

Используются `http_server_request_duration_seconds_count` и `http_server_request_duration_seconds_bucket` с кодом `http_response_status_code`. При отсутствии соответствующей метрики запрос переключается на `dd_service_http_request_duration_seconds_count` или `dd_service_http_request_duration_seconds_bucket` с кодом `http_status_code`. Счётчики и гистограммы выбираются независимо. Внутри каждого семейства сначала проверяется точное совпадение полной метки `service`, затем `service_name`. Источники не складываются.

Для перцентилей нужны бакеты гистограммы. Если экспортируется только `_count`, остальные HTTP-графики продолжат работать. Без меток кодов будет доступен общий RPS, а графики ошибок останутся пустыми.

### HTTP Client

Сразу после входящего HTTP расположен сворачиваемый блок исходящих вызовов выбранного сервиса. Таблица **Outbound destinations** показывает средние за последние 5 минут RPS, 4xx/с, 5xx/с, прочие ошибки в секунду и время ответа p95 и p99 по каждому направлению. По умолчанию самые загруженные направления идут первыми. Ниже четыре графика показывают изменения RPS, ошибок с разбивкой по причинам, p95 и p99 за выбранный интервал. Окно расчёта в каждой точке составляет 5 минут.

| Семейство метрик | Направление | Признаки ошибок |
|---|---|---|
| `http_client_request_duration_seconds_*` | `http_request_method`, `server_address` при наличии, `url_template` | `http_response_status_code`, `error_type` |
| `dd_service_http_client_request_duration_seconds_*` | `operation` | `http_status_code`, `error` |

Для RPS и ошибок используются счётчики `_count`. Для p95 и p99 бакеты `_bucket` объединяются по направлению и `le` по всем репликам. Приоритет семейств и меток сервиса тот же, что у входящего HTTP. Если шаблон содержит только путь и метрики не передают хост, одинаковые методы и пути у разных получателей объединяются. Когда направление определить невозможно, запросы видны как `Unknown destination`.

В 4xx и 5xx входят все ответы соответствующего класса. В **Other errors/s** входят остальные вызовы с непустым `error_type` или `error=true`, в том числе таймауты без кода ответа. Ошибка с кодом 503 и заполненным `error_type` учитывается только в 5xx. Описание ошибки в легенде берётся из кода ответа или `error_type`. Если доступен только флаг ошибки, отображается `Client error`.

### Kubernetes Pods

Для выбора Pod значение Service должно иметь вид `<имя workload>.<namespace>`, например `payment-api.online`. Разделитель — последняя точка. Для Deployment связь определяется по владельцам Pod → ReplicaSet → Deployment, для StatefulSet — по прямому владельцу. Во время rollout видны обе версии Deployment. Фильтры зависимостей на этот блок не влияют.

| Панель | Что показывает |
|---|---|
| CPU usage · cores | Среднее число занятых ядер за 5 минут по каждому Pod. Например, 0,5 ядра соответствует 500m. |
| CPU usage / limit | Потребление CPU каждого контейнера в процентах от его лимита. |
| CPU throttling | Доля периодов CFS с ограничением CPU за 5 минут по контейнерам. Это доля периодов, а не процент потерянного процессорного времени. |
| RAM · working set | Сумма рабочего набора памяти контейнеров каждого Pod. |
| RAM usage / limit | Рабочий набор памяти каждого контейнера в процентах от его лимита. |
| OOM events · 5m | Прирост счётчика событий нехватки памяти за последние 5 минут по каждому Pod. |
| Pods & restarts | Нода и число рестартов контейнеров за последние 15 минут. У Pod без назначенной ноды поле Node пустое. |
| Container issues · now | Причина текущего ожидания или завершения контейнера, кроме Completed. После восстановления строка исчезает. |

Для этих графиков нужны метрики cAdvisor и kube-state-metrics в одном источнике данных. При пустом блоке проверьте `kube_pod_owner` и для Deployment также `kube_replicaset_owner`. Для CPU и памяти используются `container_cpu_usage_seconds_total` и `container_memory_working_set_bytes`. В абсолютное потребление входят все наблюдаемые контейнеры, кроме служебного POD и рядов с пустым именем контейнера. Графики процентов показывают только контейнеры с положительным лимитом в `kube_pod_container_resource_limits`.

Throttling требует `container_cpu_cfs_throttled_periods_total` и `container_cpu_cfs_periods_total`. Для OOM нужен `container_oom_events_total`. Отсутствие счётчика оставляет пробел на графике. Таблицы используют `kube_pod_info`, `kube_pod_container_status_restarts_total`, `kube_pod_container_status_waiting_reason` и `kube_pod_container_status_terminated_reason`. Общая шкала Up и Ready остаётся в разделе **Service & dependency health**.

## Где менять настройки

Полный профиль лежит в defaults.libsonnet. Пользовательские изменения вносите в config.libsonnet. Пример замены всего списка на два алерта и один дашборд

```jsonnet
(import 'defaults.libsonnet') {
  namespace: 'monitoring',
  ownerLabel: 'label_owner',
  ruleLabels: { role: 'alerts' },
  alerts: {
    KubePodCrashLooping: { scope: 'pod', severity: 'critical', 'for': '5m' },
    KubeContainerOOMKilled: { scope: 'pod', severity: 'critical', 'for': '0m' },
  },
  dashboards: ['k8s-resources-pod.json'],
}
```

Для точечной настройки используйте `alerts+: { KubePodCrashLooping+: { 'for': '10m' } }`. Если меняете время ожидания, проверьте текст исходных аннотаций на упоминание прежнего времени. В upstream можно менять селекторы job. Профиль рассчитан на один кластер на источник данных. Сопоставление идёт по namespace и pod либо deployment. При общих данных нескольких кластеров одноимённые объекты могут смешиваться. Префикс cluster: в именах recording rules сохранён для совместимости с Grafana.

## Алерты Kubernetes по умолчанию

| Правило | Условие | for |
|---|---|---|
| KubePodCrashLooping | CrashLoopBackOff за последние 5 минут | 5m |
| KubePodNotReady | В полном профиле Pod в Running, но условие Ready не выполнено | 15m |
| KubePodPending | Pod остаётся в Pending | 10m |
| KubePodUnschedulable | Планировщик не может назначить Pod на ноду | 5m |
| KubePodUnknown | Фаза Unknown или удаление с причиной NodeLost | 5m |
| KubePodFailed | Фаза Failed | 1m |
| KubePodEvicted | Причина Evicted | 1m |
| KubePodStuckTerminating | Pod остаётся после наступления времени удаления | 15m |
| KubeContainerWaiting | Ожидание кроме CrashLoopBackOff | 1h |
| KubeDeploymentReplicasMismatch | Доступных реплик меньше желаемого и обновлённые реплики не менялись 10 минут | 15m |
| KubeDeploymentRolloutStuck | Progressing=False | 15m |
| KubeContainerOOMKilled | Рост container_oom_events_total за 5 минут | 0m |
| KubeContainerFrequentRestarts | Не менее restartThreshold рестартов за 15 минут | 1m |
| KubeContainerImagePullFailed | ErrImagePull или ImagePullBackOff | 5m |

### Состояния Pod

Шесть правил из `lib/pod-alerts.libsonnet` имеют уровень `warning`. Они используют [метрики Pod из kube-state-metrics](https://github.com/kubernetes/kube-state-metrics/blob/main/docs/metrics/workload/pod-metrics.md) и селектор `upstream.kubeStateMetricsSelector`. В аннотации `dashboard_url` подставляются namespace и имя Pod. Для полной ссылки укажите `grafanaUrl`. Если у метрики есть `uid`, при пересоздании Pod с прежним именем таймер начинается заново.

- Проверка планирования использует `kube_pod_status_unschedulable` или `kube_pod_status_scheduled{condition="false"}`. Причина `SchedulingGated` исключает намеренное ожидание. Шесть новых правил исключают Pod с владельцем Job по `kube_pod_owner`.
- Для удаления используется `kube_pod_deletion_timestamp`. Таймер начинается после наступления срока удаления. При активной причине `NodeLost` или фазе `Unknown` срабатывает KubePodUnknown. Для определения причин нужен `kube_pod_status_reason`.
- В полном наборе KubePodNotReady оставляет Pending и Unknown отдельным правилам. KubePodPending пропускает проблемы планирования и загрузки образа, а KubePodFailed пропускает Evicted. Если специальное правило не выбрано, общее сохраняет охват. Поэтому одиночный пример может иметь более широкое условие, чем тот же алерт в наборе.
- Состояние Succeeded не вызывает тревогу. Failed и Evicted проверяются, пока Pod виден в этом состоянии и удаление не началось. Если старый Pod остаётся в Kubernetes, алерт может сохраняться после запуска замены.

Остальные правила Kubernetes берутся из Kubernetes Mixin и `lib/alerts.libsonnet`. Для нового правила Kubernetes добавьте объект в `custom` и укажите в `alerts` его имя и `scope` со значением `pod` или `deployment`. Прикладные правила определены в `lib/service-alerts.libsonnet` и используют `scope: 'service'`. Результат выражения должен сохранять ключи сопоставления. Не включайте одновременно upstream join_labels и локальное обогащение для тех же меток.

## Кому отправлять

Для `scope: 'service'` команда определяется по полному имени вызывающего сервиса `<workload>.<namespace>`. Учитываются `ownerLabel` из `kube_deployment_labels`, `kube_statefulset_labels` и метки Pod этого workload через `kube_pod_labels`, `kube_pod_owner` и `kube_replicaset_owner`. Если единственного владельца установить нельзя, алерт получает `team="unassigned"`. При отказе зависимости команда берётся у вызывающего сервиса.

Проверьте в VMUI `kube_pod_labels{label_owner!=""}` и `kube_deployment_labels{label_owner!=""}`. ownerLabel означает имя метки в VictoriaMetrics. Для Kubernetes label owner обычно требуется включить owner в allowlist kube-state-metrics для соответствующего вида объекта. Метка Pod не переносится на Deployment. Если владелец есть только на Pod, для Deployment будет team="unassigned". При конфликтующих владельцах действует тот же резервный маршрут. Настройте получателя для unassigned в Alertmanager отдельно. Сборка не меняет маршрутизацию.

## Результат make generate

| Путь в generated/ | Назначение |
|---|---|
| vmrule.yaml | Алерты для VictoriaMetrics Operator |
| vmrule-recording.yaml | Отдельный VMRule с группами k8s.rules.* для дашбордов |
| rules.yaml | Те же алерты для обычного vmalert |
| recording-rules.yaml | Те же recording rules для обычного vmalert |
| dashboards/*.json | Три дашборда Kubernetes, карта зависимостей сервисов и пять дашбордов Middleware |

Выберите один формат загрузки правил. Не дублируйте уже установленные правила и UID дашбордов. Проверьте namespace и ruleSelector у VMAlert, запись результатов recording rules и соответствие job в метриках. Дашборды сохраняют штатные фильтры Mixin. Переменная team в них не добавлена. Длительный ImagePullBackOff может вызвать и общий KubeContainerWaiting. При необходимости исключите его из профиля. Каталог generated/dashboards предназначен только для результатов сборки, его JSON обновляются при каждом запуске.

## Сворачиваемые блоки Grafana

Нажмите на заголовок строки, чтобы свернуть или раскрыть блок. По умолчанию все строки раскрыты.

| Дашборд | Строки |
|---|---|
| Namespace | Overview, CPU, Memory, Network, Storage I/O |
| Pod | CPU, Memory, Network, Storage I/O |
| Workload | CPU, Memory, Network |

Границы строк задаются в `lib/rows.libsonnet` по заголовку первой панели блока. После обновления Mixin сборка сообщит, если панель переименована или порядок блоков изменился.

## Проверка

`make test` собирает текущий профиль с проверками имён и структуры дашбордов. Затем в `.test/` независимо собирается эталонный профиль `defaults.libsonnet`. vmalert-tool проверяет все 21 правило на синтетических данных, включая переходы между состояниями Pod, полную и частичную деградацию, восстановление, исчезновение метрик, изоляцию namespace и конфликт владельцев. Новые сценарии добавляйте в `tests/`. Изменения в `config.libsonnet` не меняют эталонные ожидания. Доставка в Alertmanager, доступность метрик и отображение в Grafana проверяются отдельно.
