# Adding Connector Plugins Via Helm

While Trino comes with a large number of built-in connector plugins, 
there are a wide variety of third-party plugins that can be added so
Trino can connect to additional sources. 
In Metrino, these plugins can be added via your values.yaml file.
This file demonstrates how to do so by showing how to add an [OpenAPI plugin](//github.com/nineinchnick/trino-openapi/).
Adding most other plugins will follow the same exact set of steps.


First, you must create the appropriate Volume and VolumeMount for the plugin to live in on the coordinator (under `trino.coordinator`).
As we are adding an OpenAPI plugin, we name it `openapi-plugin` and set its mount path to `/usr/lib/trino/plugin/openapi`.
The mount is set to read-only, as Trino will never have to write to the folder.
Additionally, due to YAML limitations, you must copy the `trino-groups` Volume and VolumeMount configuration, as shown in the xample below.
```yaml
    additionalVolumes:
      # From the chart's values.yaml.
      - name: trino-groups
        emptyDir: {}
      - name: openapi-plugin
        emptyDir: {}
    additionalVolumeMounts:
      # From the chart's values.yaml.
      - name: trino-groups
        mountPath: /etc/trino-groups
        readOnly: true
      - name: openapi-plugin
        mountPath: /usr/lib/trino/plugin/openapi
        readOnly: true
```

Next, the same Volume and VolumeMount must be created for the workers (under `trino.worker`).
As the workers do not have any additional volumes, their configuration is simpler.

```yaml
    additionalVolumes:
      - name: openapi-plugin
        emptyDir: {}
    additionalVolumeMounts:
      - name: openapi-plugin
        mountPath: /usr/lib/trino/plugin/openapi
        readOnly: true
```

Finally, the proper init containers must be created (under `trino.initContainers`).
This has three substeps.

The first step is adding the following yaml under `trino.initContainers.coordinator`, which is necessary due to the yaml limitiations mentioned above.

```yaml
      - name: metabase-sync
        image: '{{ printf "%s/%s:%s" .Values.identityImage.registry .Values.identityImage.repository (required "trino.identityImage.tag is required (CI sets it)" .Values.identityImage.tag) }}'
        command: ["metabase-sync"]
        restartPolicy: Always
        env:
          - name: METABASE_URL
            value: '{{ include "metrino.metabase.url" . }}'
          # Read on every sync from the metabase-api-key volume above.
          - name: METABASE_KEY_FILE
            value: /etc/metabase-api-key/api-key
          - name: GROUP_FILE
            value: /groups/group.txt
          - name: SYNC_INTERVAL
            value: "30s"
        startupProbe:
          exec:
            command: ["test", "-f", "/groups/group.txt"]
          periodSeconds: 2
          failureThreshold: 30
        volumeMounts:
          - name: trino-groups
            mountPath: /groups
          - name: metabase-api-key
            mountPath: /etc/metabase-api-key
            readOnly: true
        securityContext:
          runAsNonRoot: true
          runAsUser: 65534
          runAsGroup: 65534
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
```

Next, the actual init container that downloads the plugin must be defined. 
Below, the init container for downloading the openAPI plugin is defined.
The following parts should be modified for adding a different plugin:

* The anchor `&download-openapi-plugin` should be changed to the name of the downloaded plugin.
* Likewise, the name of the container should be changed to have the name of the appropriate function.
* The `value` under `PLUGIN_URL` in `env` should be a link to a zip file of the plugin.
* The `value` under `PLUGIN_SHA256` in `env` should be the SHA256 checksum provided in the download location
* In `volumeMounts`, the `name` should be the name of the volume defined earlier in `additionalVolumes`.


```yaml
      - &download-openapi-plugin
        name: download-openapi-plugin
        image: alpine:3.24.2
        env:
          - name: PLUGIN_URL
            value: https://github.com/nineinchnick/trino-openapi/releases/download/v2.1/trino-openapi-2.1.zip
          - name: PLUGIN_SHA256
            value: a2b27bffde6f9f1416d30daa0ae8d5baecb2490bf08f86711dcc99af35936b85
        command:
          - sh
          - -euc
          - |
            wget -qO /tmp/plugin.zip "$PLUGIN_URL"
            echo "$PLUGIN_SHA256  /tmp/plugin.zip" | sha256sum -c -
            unzip -jq /tmp/plugin.zip -d /plugin
        volumeMounts:
          - name: openapi-plugin
            mountPath: /plugin
        securityContext:
          runAsNonRoot: true
          runAsUser: 65534
          runAsGroup: 65534
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
```

Finally, the initContainer needs to be defined for the worker as well.
This can be done by expanding the previously defined anchor, as demonstrated below.


```yaml
    worker:
      - *download-openapi-plugin
```

All together, this gives a `trino` section of `values.yaml` that looks like the following:


```yaml
trino:
  coordinator:
   additionalVolumes:
      # From the chart's values.yaml.
      - name: trino-groups
        emptyDir: {}
      # From the chart's values.yaml: the same Secret as metabase.apiKeySecret. Optional, so the pods start
      # without it.
      - name: metabase-api-key
        secret:
          secretName: metabase-api-key
          optional: true
      - name: openapi-plugin
        emptyDir: {}
    additionalVolumeMounts:
      # From the chart's values.yaml.
      - name: trino-groups
        mountPath: /etc/trino-groups
        readOnly: true
      - name: openapi-plugin
        mountPath: /usr/lib/trino/plugin/openapi
        readOnly: true
  worker:
    additionalVolumes:
      - name: openapi-plugin
        emptyDir: {}
    additionalVolumeMounts:
      - name: openapi-plugin
        mountPath: /usr/lib/trino/plugin/openapi
        readOnly: true
  initContainers:
    coordinator:
      # From the chart's values.yaml.
      - name: metabase-sync
        image: '{{ printf "%s/%s:%s" .Values.identityImage.registry .Values.identityImage.repository (required "trino.identityImage.tag is required (CI sets it)" .Values.identityImage.tag) }}'
        command: ["metabase-sync"]
        restartPolicy: Always
        env:
          - name: METABASE_URL
            value: '{{ include "metrino.metabase.url" . }}'
          # Read on every sync from the metabase-api-key volume above.
          - name: METABASE_KEY_FILE
            value: /etc/metabase-api-key/api-key
          - name: GROUP_FILE
            value: /groups/group.txt
          - name: SYNC_INTERVAL
            value: "30s"
        startupProbe:
          exec:
            command: ["test", "-f", "/groups/group.txt"]
          periodSeconds: 2
          failureThreshold: 30
        volumeMounts:
          - name: trino-groups
            mountPath: /groups
          - name: metabase-api-key
            mountPath: /etc/metabase-api-key
            readOnly: true
        securityContext:
          runAsNonRoot: true
          runAsUser: 65534
          runAsGroup: 65534
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
      - &download-openapi-plugin
        name: download-openapi-plugin
        image: alpine:3.24.2
        env:
          - name: PLUGIN_URL
            value: https://github.com/nineinchnick/trino-openapi/releases/download/v2.1/trino-openapi-2.1.zip
          - name: PLUGIN_SHA256
            value: a2b27bffde6f9f1416d30daa0ae8d5baecb2490bf08f86711dcc99af35936b85
        command:
          - sh
          - -euc
          - |
            wget -qO /tmp/plugin.zip "$PLUGIN_URL"
            echo "$PLUGIN_SHA256  /tmp/plugin.zip" | sha256sum -c -
            unzip -jq /tmp/plugin.zip -d /plugin
        volumeMounts:
          - name: openapi-plugin
            mountPath: /plugin
        securityContext:
          runAsNonRoot: true
          runAsUser: 65534
          runAsGroup: 65534
          allowPrivilegeEscalation: false
          capabilities:
            drop: ["ALL"]
    worker:
      - *download-openapi-plugin
```
