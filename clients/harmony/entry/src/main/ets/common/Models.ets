export interface GcUser {
  id: number;
  username: string;
  display_name: string;
  color?: string;
  has_avatar?: boolean;
  avatar_updated_at?: number;
}

export interface GcMember {
  id: number;
  username: string;
  display_name: string;
  color?: string;
  role?: string;
  online?: boolean;
  has_avatar?: boolean;
  avatar_updated_at?: number;
  last_read_message_id?: number;
}

export interface GcRoom {
  id: number;
  kind: string; // group | private_dm | private_agent
  title: string;
  announcement?: string;
  my_role?: string;
  unread: number;
  mentioned?: boolean;
  last_msg?: string;
  last_sender?: string;
  last_at?: number;
  last_id?: number;
  members: GcMember[];
}

export interface GcFile {
  id: number;
  name: string;
  mime: string;
  size: number;
}

export interface GcReaction {
  emoji: string;
  count: number;
  users: number[];
}

export interface GcReplyTo {
  id: number;
  sender_name: string;
  content: string;
}

export interface GcMessage {
  id: number;
  room_id: number;
  sender_id: number;
  sender_name: string;
  kind: string;
  content: string;
  created_at: number;
  file?: GcFile;
  recalled?: boolean;
  reply_to?: GcReplyTo;
  reactions?: GcReaction[];
  mentions?: string[];
  client_msg_id?: string;
  read_by?: number[];
  read_count?: number;
  pending?: boolean;
  failed?: boolean;
}

export interface GcEvent {
  type: string;
  room_id?: number;
  user_id?: number;
  message_id?: number;
  sender_name?: string;
  announcement?: string;
  title?: string;
  content?: string;
  message?: GcMessage;
}

export interface GcCapability {
  id: string;
  name: string;
  description?: string;
  enabled: boolean;
}

export interface GcCapabilities {
  tools: GcCapability[];
  skills: GcCapability[];
  model: string;
  note?: string;
}

export interface PreviewLink {
  name: string;
  path: string;
}

export function previewLinks(content: string): PreviewLink[] {
  const links: PreviewLink[] = [];
  const re = /\[([^\]]+)\]\((\/gc-api\/api\/rooms\/\d+\/preview\/[^)\s]+)\)/g;
  let m: RegExpExecArray | null = re.exec(content);
  while (m !== null) {
    links.push({ name: m[1], path: m[2] });
    m = re.exec(content);
  }
  return links;
}

export function displayText(content: string): string {
  let text = content;
  for (const link of previewLinks(content)) {
    text = text.replace(`[${link.name}](${link.path})`, link.name);
  }
  return text;
}

export function previewKind(name: string, mime: string): string {
  const lower = name.toLowerCase();
  const dot = lower.lastIndexOf('.');
  const ext = dot >= 0 ? lower.substring(dot + 1) : '';
  if (ext === 'html' || ext === 'htm' || mime === 'text/html') {
    return 'html';
  }
  if (mime.startsWith('image/') ||
    ['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'bmp'].indexOf(ext) >= 0) {
    return 'image';
  }
  if (ext === 'pdf' || mime === 'application/pdf') {
    return 'pdf';
  }
  if (ext === 'md' || ext === 'markdown') {
    return 'markdown';
  }
  if (ext === 'csv' || ext === 'tsv') {
    return 'csv';
  }
  if (mime.startsWith('audio/') ||
    ['mp3', 'wav', 'ogg', 'm4a', 'webm'].indexOf(ext) >= 0) {
    return 'audio';
  }
  if (mime.startsWith('video/') || ext === 'mp4' || ext === 'mov') {
    return 'video';
  }
  if (mime.startsWith('text/') ||
    ['txt', 'json', 'js', 'ts', 'tsx', 'py', 'ets', 'kt', 'swift', 'css',
      'xml', 'yml', 'yaml', 'toml', 'sh', 'log'].indexOf(ext) >= 0) {
    return 'code';
  }
  return 'file';
}

export function mimeForName(name: string): string {
  const lower = name.toLowerCase();
  const dot = lower.lastIndexOf('.');
  const ext = dot >= 0 ? lower.substring(dot + 1) : '';
  switch (ext) {
    case 'png': return 'image/png';
    case 'jpg': case 'jpeg': return 'image/jpeg';
    case 'gif': return 'image/gif';
    case 'webp': return 'image/webp';
    case 'svg': return 'image/svg+xml';
    case 'bmp': return 'image/bmp';
    case 'html': case 'htm': return 'text/html';
    case 'pdf': return 'application/pdf';
    case 'md': return 'text/markdown';
    case 'csv': return 'text/csv';
    case 'tsv': return 'text/tab-separated-values';
    case 'txt': return 'text/plain';
    case 'json': return 'application/json';
    case 'mp3': return 'audio/mpeg';
    case 'wav': return 'audio/wav';
    case 'ogg': return 'audio/ogg';
    case 'm4a': return 'audio/mp4';
    case 'webm': return 'audio/webm';
    case 'mp4': return 'video/mp4';
    case 'mov': return 'video/quicktime';
    default: return 'application/octet-stream';
  }
}

export function formatSize(size: number): string {
  if (size < 1024) {
    return `${size} B`;
  }
  if (size < 1024 * 1024) {
    return `${(size / 1024).toFixed(1)} KB`;
  }
  return `${(size / 1024 / 1024).toFixed(1)} MB`;
}

export function formatClock(epochSec: number): string {
  const d = new Date(epochSec * 1000);
  const now = new Date();
  const hh = `${d.getHours()}`.padStart(2, '0');
  const mm = `${d.getMinutes()}`.padStart(2, '0');
  if (d.toDateString() === now.toDateString()) {
    return `${hh}:${mm}`;
  }
  const yesterday = new Date(now.getTime() - 86400000);
  if (d.toDateString() === yesterday.toDateString()) {
    return `昨天 ${hh}:${mm}`;
  }
  return `${d.getMonth() + 1}月${d.getDate()}日 ${hh}:${mm}`;
}
