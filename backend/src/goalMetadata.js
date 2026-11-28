const validDate = value => typeof value === 'string' &&
  /^\d{4}-\d{2}-\d{2}$/.test(value) &&
  !Number.isNaN(Date.parse(`${value}T00:00:00Z`)) &&
  new Date(`${value}T00:00:00Z`).toISOString().slice(0, 10) === value;

export function validGoalMetadata(data) {
  return (data.startsOn === undefined || data.startsOn === '' || validDate(data.startsOn)) &&
    (!data.startsOn || !data.targetDate || data.startsOn <= data.targetDate) &&
    (data.description === undefined || (typeof data.description === 'string' && data.description.length <= 500)) &&
    (data.priority === undefined || ['low', 'normal', 'high'].includes(data.priority)) &&
    (data.status === undefined || ['active', 'paused', 'archived'].includes(data.status)) &&
    (data.icon === undefined || ['general', 'laptop', 'phone', 'motorcycle', 'travel', 'home', 'education', 'emergency', 'investment', 'debt'].includes(data.icon));
}

export function validGoalOpening(data) {
  return data?.savedAmount === 0;
}
