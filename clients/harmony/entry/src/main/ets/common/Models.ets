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
}

export interface GcRoom {
  id: number;
  kind: string;
  title: string;
  announcement?: string;
  unread: number;
  mentioned?: boolean;
  last_msg?: string;
  last_sender?: string;
  last_at?: number;
  members: GcMember[];
}

export interface GcFile {
  id: number;
  name: string;
  mime: string;
  size: number;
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
