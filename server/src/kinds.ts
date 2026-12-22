import type { Item } from './tago.ts';

const MIN = 60;
const DAY = 24 * 60 * MIN;

export interface Kind {
  path: string;
  /** 하루 한도는 API(서비스)마다 따로 센다 */
  api: 'arrival' | 'route' | 'location' | 'stop';
  /** 앱이 보내는 id 이름 → TAGO 이름. 없으면 도시 전체 목록 */
  id?: [string, string];
  rows: number;
  /** 이 시간(초) 안이면 새것으로 본다 */
  fresh: number;
  /** 이 시간(초) 안이면 일단 보여주고 뒤에서 새로 받는다 */
  stale: number;
  /** 앱에서 쓰는 필드만 남긴다 */
  fields: string[];
}

const STOP_FIELDS = ['nodeid', 'nodeno', 'nodenm', 'gpslati', 'gpslong'];
const ROUTE_FIELDS = ['routeid', 'routeno', 'routetp', 'startnodenm', 'endnodenm', 'startvehicletime', 'endvehicletime', 'intervaltime'];

export const KINDS: Record<string, Kind> = {
  arrivals: {
    path: 'ArvlInfoInqireService/getSttnAcctoArvlPrearngeInfoList', api: 'arrival',
    id: ['node', 'nodeId'], rows: 100, fresh: 15, stale: 3 * MIN,
    fields: ['routeid', 'routeno', 'routetp', 'arrtime', 'arrprevstationcnt', 'vehicletp'],
  },
  buses: {
    path: 'BusLcInfoInqireService/getRouteAcctoBusLcList', api: 'location',
    id: ['route', 'routeId'], rows: 100, fresh: 15, stale: MIN,
    fields: ['vehicleno', 'gpslati', 'gpslong', 'nodeid', 'nodeord'],
  },
  route: {
    path: 'BusRouteInfoInqireService/getRouteInfoIem', api: 'route',
    id: ['route', 'routeId'], rows: 10, fresh: DAY, stale: 30 * DAY, fields: ROUTE_FIELDS,
  },
  'route-stops': {
    path: 'BusRouteInfoInqireService/getRouteAcctoThrghSttnList', api: 'route',
    id: ['route', 'routeId'], rows: 500, fresh: DAY, stale: 30 * DAY,
    fields: [...STOP_FIELDS, 'nodeord', 'updowncd'],
  },
  // 이 정류장에 서는 모든 노선 (지금 운행 중이 아니어도)
  'stop-routes': {
    path: 'BusSttnInfoInqireService/getSttnThrghRouteList', api: 'stop',
    id: ['node', 'nodeid'], rows: 200, fresh: DAY, stale: 30 * DAY, fields: ROUTE_FIELDS,
  },
  stops: {
    path: 'BusSttnInfoInqireService/getSttnNoList', api: 'stop',
    rows: 10000, fresh: DAY, stale: 60 * DAY, fields: STOP_FIELDS,
  },
  routes: {
    path: 'BusRouteInfoInqireService/getRouteNoList', api: 'route',
    rows: 2000, fresh: DAY, stale: 60 * DAY, fields: ROUTE_FIELDS,
  },
};

export const CITIES = ['34040', '34010'];

export function pick(items: Item[], fields: string[]): Item[] {
  return items.map((it) => Object.fromEntries(fields.filter((f) => it[f] !== undefined).map((f) => [f, it[f]])));
}
