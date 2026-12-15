"""Builds infra/elk/kibana/fareops-dashboard.ndjson (data views, saved searches, visualizations,
dashboard). Usage: python3 scripts/build_kibana_dashboard.py infra/elk/kibana/fareops-dashboard.ndjson

Objects are written in the 7.17 saved-object format; Kibana 8 migrates them on import.
"""
import json
import sys

V = "7.17.0"
INF, LOGS = "fareops-inference", "fareops-logs"


def ssj(index_ref=True, query=""):
    d = {"query": {"query": query, "language": "kuery"}, "filter": []}
    if index_ref:
        d["indexRefName"] = "kibanaSavedObjectMeta.searchSourceJSON.index"
    return json.dumps(d)


def index_pattern(id_, title):
    return {"type": "index-pattern", "id": id_, "attributes": {"title": title, "timeFieldName": "@timestamp"},
            "references": [], "migrationVersion": {"index-pattern": "7.11.0"}, "coreMigrationVersion": V}


def xy_params(kind, y_title):
    return {
        "type": kind, "grid": {"categoryLines": False}, "addTooltip": True, "addLegend": True,
        "legendPosition": "right", "times": [], "addTimeMarker": False, "thresholdLine": {"show": False},
        "categoryAxes": [{"id": "CategoryAxis-1", "type": "category", "position": "bottom", "show": True,
                          "style": {}, "scale": {"type": "linear"}, "labels": {"show": True, "filter": True, "truncate": 100},
                          "title": {}}],
        "valueAxes": [{"id": "ValueAxis-1", "name": "LeftAxis-1", "type": "value", "position": "left", "show": True,
                       "style": {}, "scale": {"type": "linear", "mode": "normal"},
                       "labels": {"show": True, "rotate": 0, "filter": False, "truncate": 100},
                       "title": {"text": y_title}}],
        "seriesParams": [{"show": True, "type": kind, "mode": "stacked" if kind == "histogram" else "normal",
                          "data": {"label": y_title, "id": "1"}, "valueAxis": "ValueAxis-1",
                          "drawLinesBetweenPoints": True, "lineWidth": 2, "showCircles": True, "interpolate": "linear"}],
    }


def date_hist(id_="2"):
    return {"id": id_, "enabled": True, "type": "date_histogram", "schema": "segment",
            "params": {"field": "@timestamp", "interval": "auto", "min_doc_count": 1, "extended_bounds": {},
                       "useNormalizedEsInterval": True, "scaleMetricValues": False, "drop_partials": False}}


def terms(field, id_="3", schema="group", size=5):
    return {"id": id_, "enabled": True, "type": "terms", "schema": schema,
            "params": {"field": field, "size": size, "order": "desc", "orderBy": "1", "otherBucket": False,
                       "missingBucket": False}}


def vis(id_, title, vtype, params, aggs, index, desc=""):
    state = {"title": title, "type": vtype, "params": params, "aggs": aggs}
    return {"type": "visualization", "id": id_,
            "attributes": {"title": title, "description": desc, "version": 1, "uiStateJSON": "{}",
                           "visState": json.dumps(state), "kibanaSavedObjectMeta": {"searchSourceJSON": ssj()}},
            "references": [{"name": "kibanaSavedObjectMeta.searchSourceJSON.index", "type": "index-pattern", "id": index}],
            "migrationVersion": {"visualization": V}, "coreMigrationVersion": V}


def search(id_, title, query, columns, index, desc=""):
    return {"type": "search", "id": id_,
            "attributes": {"title": title, "description": desc, "hits": 0, "columns": columns,
                           "sort": [["@timestamp", "desc"]], "version": 1,
                           "kibanaSavedObjectMeta": {"searchSourceJSON": ssj(query=query)}},
            "references": [{"name": "kibanaSavedObjectMeta.searchSourceJSON.index", "type": "index-pattern", "id": index}],
            "migrationVersion": {"search": V}, "coreMigrationVersion": V}


count = {"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {}}
avg_err = {"id": "1", "enabled": True, "type": "avg", "schema": "metric", "params": {"field": "abs_error",
           "customLabel": "Mean absolute error (USD)"}}

objs = [
    index_pattern(INF, "fareops-inference-*"),
    index_pattern(LOGS, "fareops-logs-*"),
    vis("fareops-predictions-by-version", "Predictions per model version", "line",
        xy_params("line", "Predictions"), [count, date_hist(), terms("model_version")], INF,
        "Labelled predictions served, split by the model version that served them"),
    vis("fareops-mae-by-version", "Mean absolute error by model version", "line",
        xy_params("line", "Mean absolute error (USD)"), [avg_err, date_hist(), terms("model_version")], INF,
        "|prediction - actual fare| from fare-api's inference log; drift shows up as a jump"),
    vis("fareops-requests-by-pod", "Requests by pod", "pie",
        {"type": "pie", "addTooltip": True, "addLegend": True, "legendPosition": "right", "isDonut": True,
         "labels": {"show": False, "values": True, "last_level": True, "truncate": 100}},
        [count, terms("pod", id_="2", schema="segment", size=10)], INF,
        "Canary traffic split: share of predictions served by each fare-api pod"),
    vis("fareops-logs-by-service", "Log events by service", "histogram",
        xy_params("histogram", "Log events"), [count, date_hist(), terms("service")], LOGS,
        "Application log lines per service (probe and scrape lines dropped in Logstash)"),
    vis("fareops-logs-by-level", "Log events by level", "pie",
        {"type": "pie", "addTooltip": True, "addLegend": True, "legendPosition": "right", "isDonut": True,
         "labels": {"show": True, "values": True, "last_level": True, "truncate": 100}},
        [count, terms("log_level", id_="2", schema="segment", size=6)], LOGS, "INFO / WARNING / ERROR mix"),
    search("fareops-loop-events", "Self-healing loop events",
           "fareops.event:* or logger:watcher",
           ["service", "fareops.event", "fareops.mode", "fareops.version", "fareops.candidate_mae",
            "fareops.champion_mae", "fareops.committed", "log_message"], LOGS,
           "Trainer JSON events (evaluated / registered / gitops) and watcher promotions and rollbacks"),
    search("fareops-warnings", "Warnings and errors", "log_level:(WARNING or ERROR or CRITICAL)",
           ["service", "log_level", "logger", "log_message"], LOGS, ""),
]

panels = [  # (object id, type, x, y, w, h)
    ("fareops-predictions-by-version", "visualization", 0, 0, 24, 14),
    ("fareops-mae-by-version", "visualization", 24, 0, 24, 14),
    ("fareops-requests-by-pod", "visualization", 0, 14, 16, 14),
    ("fareops-logs-by-service", "visualization", 16, 14, 20, 14),
    ("fareops-logs-by-level", "visualization", 36, 14, 12, 14),
    ("fareops-loop-events", "search", 0, 28, 48, 16),
    ("fareops-warnings", "search", 0, 44, 48, 12),
]
pj, refs = [], []
for i, (oid, typ, x, y, w, h) in enumerate(panels, 1):
    pj.append({"version": V, "type": typ, "gridData": {"x": x, "y": y, "w": w, "h": h, "i": str(i)},
               "panelIndex": str(i), "embeddableConfig": {}, "panelRefName": f"panel_{i}"})
    refs.append({"name": f"panel_{i}", "type": typ, "id": oid})
objs.append({"type": "dashboard", "id": "fareops-main",
             "attributes": {"title": "FareOps - application logs", "description":
                            "Inference activity, model error per version and self-healing loop events from the ELK pipeline",
                            "hits": 0, "panelsJSON": json.dumps(pj), "optionsJSON": json.dumps({"useMargins": True, "hidePanelTitles": False}),
                            "version": 1, "timeRestore": True, "timeFrom": "now-1h", "timeTo": "now",
                            "refreshInterval": {"pause": False, "value": 30000},
                            "kibanaSavedObjectMeta": {"searchSourceJSON": ssj(index_ref=False)}},
             "references": refs, "migrationVersion": {"dashboard": V}, "coreMigrationVersion": V})

with open(sys.argv[1], "w") as fh:
    for o in objs:
        fh.write(json.dumps(o, separators=(",", ":")) + "\n")
print(len(objs), "objects")
